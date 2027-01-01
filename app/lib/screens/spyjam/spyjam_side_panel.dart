part of '../spyjam_screen.dart';

/// Hàng máy chủ: bạn bè, các máy chủ (kéo để sắp xếp) và nút tạo mới.
class _ServerRow extends StatefulWidget {
  const _ServerRow({
    required this.controller,
    required this.palette,
    required this.showFriends,
    required this.onShowFriends,
    required this.onSelectServer,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final bool showFriends;
  final VoidCallback onShowFriends;
  final ValueChanged<String> onSelectServer;

  @override
  State<_ServerRow> createState() => _ServerRowState();
}

class _ServerRowState extends State<_ServerRow> {
  /// Bề ngang một máy chủ trong hàng, gồm cả khoảng cách.
  static const double _slot = 56;

  int? _from;

  /// Chỗ sẽ thả; null khi không kéo. Chỉ dòng báo bên dưới nghe giá trị này,
  /// vì dựng lại cả hàng giữa lúc kéo sẽ làm rơi máy chủ đang cầm.
  final ValueNotifier<int?> _to = ValueNotifier(null);

  @override
  void dispose() {
    _to.dispose();
    super.dispose();
  }

  double _x = 0;
  double _startX = 0;
  double _scroll = 0;
  double _startScroll = 0;

  void _track() {
    final from = _from;
    if (from == null) return;
    final moved = _x - _startX + _scroll - _startScroll;
    final last = widget.controller.spyServers.length - 1;
    _to.value = (from + (moved / _slot).round()).clamp(0, last);
  }

  /// "Đặt sau Spytify", theo hàng đã bỏ máy chủ đang kéo ra.
  String _dropLabel(int to) {
    final others = [...widget.controller.spyServers]..removeAt(_from!);
    return to == 0
        ? tr('Đặt lên đầu', 'Place first')
        : tr(
            'Đặt sau ${others[to - 1].name}',
            'Place after ${others[to - 1].name}',
          );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final showFriends = widget.showFriends;
    final onShowFriends = widget.onShowFriends;
    final onSelectServer = widget.onSelectServer;
    final row = SizedBox(
      height: 48,
      child: Row(
        children: [
          spyJamGlassTooltip(
            palette: p,
            message: tr('Bạn bè và tin nhắn', 'Friends and messages'),
            child: Material(
              color: showFriends ? p.textPrimary : p.surfaceElevated,
              borderRadius: BorderRadius.circular(showFriends ? 16 : 24),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('spyjam-toggle-friends'),
                onTap: onShowFriends,
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(
                    Icons.person_outline_rounded,
                    size: 24,
                    color: showFriends ? p.canvas : p.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              buildDefaultDragHandles: false,
              itemCount: c.spyServers.length,
              onReorderStart: (index) {
                HapticFeedback.mediumImpact();
                _from = index;
                _startX = _x;
                _startScroll = _scroll;
                _to.value = index;
              },
              onReorderEnd: (_) {
                _to.value = null;
                _from = null;
              },
              onReorderItem: (oldIndex, newIndex) => c.reorderSpyJamServers(
                oldIndex,
                newIndex > oldIndex ? newIndex + 1 : newIndex,
              ),
              proxyDecorator: (child, index, animation) => AnimatedBuilder(
                animation: animation,
                builder: (context, child) {
                  final t = Curves.easeOutCubic.transform(animation.value);
                  return Transform.scale(
                    scale: 1.0 + 0.1 * t,
                    child: Stack(
                      children: [
                        Material(type: MaterialType.transparency, child: child),
                        Positioned(
                          left: 0,
                          top: 0,
                          width: 48,
                          height: 48,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: p.accent.withValues(alpha: t),
                                  width: 3,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
                child: child,
              ),
              itemBuilder: (context, idx) {
                final server = c.spyServers[idx];
                final itemKey = ValueKey('srv-drag-${server.id}');
                final child = Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _ServerButton(
                    controller: c,
                    palette: p,
                    server: server,
                    showFriends: showFriends,
                    onSelect: () => onSelectServer(server.id),
                  ),
                );
                final isTouch =
                    !kIsWeb && (Platform.isAndroid || Platform.isIOS);
                if (isTouch) {
                  return ReorderableDelayedDragStartListener(
                    key: itemKey,
                    index: idx,
                    child: child,
                  );
                }
                return ReorderableDragStartListener(
                  key: itemKey,
                  index: idx,
                  child: child,
                );
              },
              footer: spyJamGlassTooltip(
                palette: p,
                message: tr(
                  'Tạo Server Spy Jam mới',
                  'Create a Spy Jam server',
                ),
                child: Material(
                  color: p.surfaceElevated,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const ValueKey('spyjam-create-server'),
                    onTap: () => showCreateSpyJamServerDialog(context, c),
                    child: SizedBox.square(
                      dimension: 48,
                      child: Icon(
                        Icons.add_rounded,
                        size: 24,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Listener(
      onPointerDown: (event) => _x = event.position.dx,
      onPointerMove: (event) {
        _x = event.position.dx;
        _track();
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (note) {
          _scroll = note.metrics.pixels;
          return false;
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row,
            ValueListenableBuilder(
              valueListenable: _to,
              builder: (context, to, _) => AnimatedSize(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: to == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _dropLabel(to),
                              key: const ValueKey('spyjam-server-drop'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: spyDisplayStyle(p, size: 22),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tr('Thả tay để xếp', 'Release to place'),
                              style: TextStyle(
                                fontSize: 14,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ],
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
    final rawUrl = server.iconUrl?.trim() ?? '';
    String? effectiveIconUrl =
        (rawUrl.startsWith('http://') ||
            rawUrl.startsWith('https://') ||
            rawUrl.startsWith('data:image/'))
        ? rawUrl
        : null;
    final isOfficial = server.id == 'srv_spytify_official';
    if (effectiveIconUrl == null && isOfficial) {
      effectiveIconUrl = widget.controller.officialServerAvatarUrl;
    }
    final iconTextLower = server.iconText.trim().toLowerCase();
    final isBrandMark =
        isOfficial ||
        iconTextLower == 'spy_logo' ||
        iconTextLower == 'spytify_mark';
    final fallbackIcon = isBrandMark
        ? SpyIcon(
            'spytify_mark',
            size: 28,
            color: active ? p.canvas : p.textPrimary,
          )
        : Text(
            server.iconText,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: active ? p.canvas : p.textPrimary,
            ),
          );
    final unread = widget.controller.unreadCountForServer(server.id);
    final mentions = widget.controller.mentionCountForServer(server.id);
    final pendingJoins = widget.controller.canManageServer(server.id)
        ? widget.controller.joinRequestsForServer(server.id).length
        : 0;
    final showUnread = unread > 0 && !active;
    final isTouch = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
    final button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSelect,
        child: Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: active
                      ? p.textPrimary
                      : (hovered ? p.borderStrong : p.surfaceElevated),
                  borderRadius: BorderRadius.circular(active ? 16 : 24),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: effectiveIconUrl != null
                    ? _buildSpyJamAvatarImage(
                        effectiveIconUrl,
                        size: 48,
                        fallback: fallbackIcon,
                      )
                    : fallbackIcon,
              ),
              if (showUnread)
                Positioned(
                  right: -3,
                  top: -3,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 20,
                      minHeight: 20,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: p.danger,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.canvas, width: 2),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      mentions > 0
                          ? '@${mentions > 99 ? '99+' : mentions}'
                          : unread > 99
                          ? '99+'
                          : '$unread',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              if (pendingJoins > 0)
                Positioned(
                  right: -3,
                  top: showUnread ? null : -3,
                  bottom: showUnread ? -3 : null,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 20,
                      minHeight: 20,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: p.accent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.canvas, width: 2),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      pendingJoins > 99 ? '99+' : '$pendingJoins',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    if (isTouch) return button;
    return spyJamGlassTooltip(
      palette: p,
      message: server.name,
      hint: pendingJoins > 0
          ? tr(
              '$pendingJoins yêu cầu xin vào · Chuột phải để tùy chọn',
              '$pendingJoins join requests · Right-click for options',
            )
          : tr(
              'Chuột phải để tắt tiếng / tùy chọn',
              'Right-click to mute or see options',
            ),
      child: button,
    );
  }
}

/// Bảng kính bên trái: máy chủ, kênh hoặc tin nhắn, bài đang phát và tài khoản.
class _SidePanel extends StatelessWidget {
  const _SidePanel({
    required this.controller,
    required this.palette,
    required this.serverRow,
    required this.body,
    required this.onOpenVoiceRoom,
  });

  static const double width = 304;

  final FerrumController controller;
  final SpyPalette palette;
  final Widget serverRow;
  final Widget body;
  final ValueChanged<String> onOpenVoiceRoom;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    // Thanh phát lớn đang mở thì không lặp lại bài hát ở đây.
    final showMiniPlayer = c.snapshot.hasTrack && c.playerBarHidden;
    return SizedBox(
      width: width,
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: 36,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                serverRow,
                const SizedBox(height: 12),
                Expanded(child: body),
                if (c.inVoiceCall)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _ConnectedVoiceCard(
                      controller: c,
                      palette: p,
                      onOpen: onOpenVoiceRoom,
                    ),
                  ),
                Divider(height: 17, color: p.borderStrong),
                if (showMiniPlayer) _PanelMiniPlayer(controller: c, palette: p),
                _VoiceProfileCard(controller: c, palette: p),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelMiniPlayer extends StatelessWidget {
  const _PanelMiniPlayer({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final snap = controller.snapshot;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: tr('Mở trình phát', 'Open player'),
              child: InkWell(
                onTap: () => controller.setPlayerBarOpen(true),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 46,
                        child: SpyArt(
                          palette: p,
                          url: snap.coverArt,
                          label: snap.title,
                          radius: 12,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              snap.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            if (snap.artist.isNotEmpty)
                              Text(
                                snap.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: p.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _RoundButton(
            palette: p,
            icon: snap.isPlaying
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            tooltip: snap.isPlaying
                ? tr('Tạm dừng', 'Pause')
                : tr('Phát', 'Play'),
            onTap: controller.togglePause,
            accent: true,
          ),
        ],
      ),
    );
  }
}

/// Báo đang nối thoại, bấm vào để trở lại phòng.
class _ConnectedVoiceCard extends StatelessWidget {
  const _ConnectedVoiceCard({
    required this.controller,
    required this.palette,
    required this.onOpen,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    return Material(
      color: p.surfaceElevated,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => onOpen(c.voiceRoomName),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                child: Row(
                  children: [
                    Icon(Icons.graphic_eq_rounded, size: 22, color: p.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Đã nối thoại', 'Voice connected'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            c.voiceRoomName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _RoundButton(
            palette: p,
            icon: Icons.call_end_rounded,
            tooltip: tr('Ngắt thoại', 'Disconnect voice'),
            onTap: () => c.toggleVoiceCall(),
            filled: false,
            color: p.danger,
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

/// Kênh trò chuyện và phòng nghe của máy chủ đang mở.
class _ChannelList extends StatelessWidget {
  const _ChannelList({
    required this.controller,
    required this.palette,
    required this.server,
    required this.screenSharing,
    required this.onSelectTextChannel,
    required this.onSelectVoiceChannel,
    required this.onOpenSettings,
    this.showHeader = true,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final SpyJamServerDto server;
  final bool screenSharing;
  final ValueChanged<String> onSelectTextChannel;
  final ValueChanged<String> onSelectVoiceChannel;
  final VoidCallback onOpenSettings;
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final own = c.spyServerDescriptions[server.id] ?? '';
    final description = own.isNotEmpty ? own : (server.description ?? '');
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (showHeader)
          Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: description,
                  child: Text(
                    server.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: spyDisplayStyle(p, size: 24),
                  ),
                ),
              ),
              _RoundButton(
                palette: p,
                icon: Icons.settings_outlined,
                tooltip: tr(
                  'Cài đặt máy chủ & Quản lý thành viên',
                  'Server settings and members',
                ),
                onTap: onOpenSettings,
                filled: false,
              ),
            ],
          ),
        if (c.canManageServer(server.id) &&
            c.joinRequestsForServer(server.id).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onOpenSettings,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.accent.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.person_add_alt_1_rounded,
                      size: 16,
                      color: p.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr(
                          '${c.joinRequestsForServer(server.id).length} yêu cầu xin vào · Duyệt',
                          '${c.joinRequestsForServer(server.id).length} join requests · Review',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        TourTarget(
          spot: TourSpot.rooms,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ListHeading(
                palette: p,
                title: tr('Phòng nghe', 'Listening rooms'),
                tooltip: tr('Thêm phòng nghe mới', 'Add a listening room'),
                onAdd: () => showCreateChannelDialog(context, c, voice: true),
              ),
              for (final ch in c.spyChannels.where((ch) => ch.kind == 'voice'))
                _VoiceRoomCard(
                  controller: c,
                  palette: p,
                  serverId: server.id,
                  channel: ch,
                  screenSharing: screenSharing,
                  onJoin: onSelectVoiceChannel,
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _ListHeading(
          palette: p,
          title: tr('Kênh chat', 'Chat channels'),
          tooltip: tr('Thêm kênh chat mới', 'Add a chat channel'),
          onAdd: () => showCreateChannelDialog(context, c, voice: false),
        ),
        for (final ch in c.spyChannels.where((ch) => ch.kind != 'voice'))
          _ChannelRow(
            palette: p,
            name: ch.name,
            preview: _preview(c.lastChannelMessage(ch.id)),
            selected: ch.id == c.activeChannelId,
            onTap: () => onSelectTextChannel(ch.id),
            onMenu: c.canManageServer(server.id)
                ? (anchor) => _showChannelMenu(anchor, c, p, ch)
                : null,
          ),
      ],
    );
  }

  /// Tin cuối viết gọn trong một dòng, ví dụ "Sao Hôm: Tối nay 9 giờ nhé".
  static String _preview(SpyJamMessageDto? message) {
    if (message == null) return '';
    final who = message.senderName;
    if ((message.sharedAlbumTitle ?? '').isNotEmpty) {
      return tr('$who đã gửi một album', '$who shared an album');
    }
    final text = previewVesperIcons(
      message.body.replaceAll(RegExp(r'\s+'), ' ').trim(),
    );
    if (text.isEmpty) {
      return (message.imageUrl ?? '').isEmpty
          ? ''
          : tr('$who đã gửi một ảnh', '$who sent a picture');
    }
    return '$who: $text';
  }
}

/// Tên một nhóm trong danh sách, kèm nút thêm.
class _ListHeading extends StatelessWidget {
  const _ListHeading({
    required this.palette,
    required this.title,
    required this.tooltip,
    required this.onAdd,
  });

  final SpyPalette palette;
  final String title;
  final String tooltip;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(title, style: spyDisplayStyle(palette, size: 20))),
      IconButton(
        tooltip: tooltip,
        onPressed: onAdd,
        color: palette.textPrimary,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        padding: EdgeInsets.zero,
        icon: const Icon(Icons.add_rounded, size: 22),
      ),
    ],
  );
}

/// Menu của một kênh hoặc phòng, chỉ người quản lý máy chủ mới thấy.
Future<void> _showChannelMenu(
  BuildContext anchor,
  FerrumController c,
  SpyPalette p,
  SpyJamChannelDto channel,
) async {
  final text = channel.kind != 'voice';
  final last = c.isLastChannelOfKind(channel);
  final picked = await showSpyAnchoredPopover<String>(
    anchorContext: anchor,
    palette: p,
    alignRight: true,
    items: [
      SpyPopoverItem(
        value: 'rename',
        label: text
            ? tr('Đổi tên kênh', 'Rename channel')
            : tr('Đổi tên phòng', 'Rename room'),
        icon: Icons.edit_outlined,
      ),
      if (last)
        SpyPopoverItem.header(
          text
              ? tr(
                  'Máy chủ cần giữ ít nhất một kênh chat',
                  'A server needs at least one chat channel',
                )
              : tr(
                  'Máy chủ cần giữ ít nhất một phòng nghe',
                  'A server needs at least one listening room',
                ),
        )
      else
        SpyPopoverItem(
          value: 'delete',
          label: text
              ? tr('Xóa kênh', 'Delete channel')
              : tr('Xóa phòng', 'Delete room'),
          icon: Icons.delete_outline_rounded,
          danger: true,
        ),
    ],
  );
  if (picked == null || !anchor.mounted) return;
  if (picked == 'rename') {
    await showRenameRoomDialog(anchor, c, channel);
    return;
  }
  // Xóa xong thì dòng này biến mất, nên giữ sẵn chỗ hiện thông báo.
  final messenger = ScaffoldMessenger.maybeOf(anchor);
  final sure = await showSpyConfirm(
    anchor,
    palette: p,
    title: text
        ? tr('Xóa kênh #${channel.name}?', 'Delete #${channel.name}?')
        : tr('Xóa phòng ${channel.name}?', 'Delete ${channel.name}?'),
    message: tr(
      'Tin nhắn trong đó cũng bị xóa với mọi người, không lấy lại được.',
      "Its messages are deleted for everyone. This can't be undone.",
    ),
    confirmLabel: text
        ? tr('Xóa kênh', 'Delete channel')
        : tr('Xóa phòng', 'Delete room'),
  );
  if (!sure) return;
  await c.deleteSpyJamChannel(channel);
  final notice = c.statusNotice;
  if (notice == null) return;
  messenger?.showSnackBar(
    SnackBar(content: Text(notice, style: const TextStyle(fontSize: 14))),
  );
}

class _ChannelMenuButton extends StatelessWidget {
  const _ChannelMenuButton({
    required this.palette,
    required this.name,
    required this.onMenu,
  });

  final SpyPalette palette;
  final String name;
  final ValueChanged<BuildContext> onMenu;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr('Tùy chọn cho $name', 'Options for $name'),
    onPressed: () => onMenu(context),
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    color: palette.textSecondary,
    icon: const Icon(Icons.more_horiz_rounded, size: 20),
  );
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({
    required this.palette,
    required this.name,
    required this.selected,
    required this.onTap,
    this.preview = '',
    this.onMenu,
  });

  final SpyPalette palette;
  final String name;

  /// Tin cuối trong kênh; trống thì chỉ hiện tên.
  final String preview;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<BuildContext>? onMenu;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? p.surfaceElevated : Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onSecondaryTap: onMenu == null ? null : () => onMenu!(context),
          child: SizedBox(
            height: preview.isEmpty ? 44 : 58,
            child: Row(
              children: [
                const SizedBox(width: 12),
                Icon(Icons.tag_rounded, size: 20, color: p.textSecondary),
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
                          fontSize: 16,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      if (preview.isNotEmpty)
                        Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: p.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onMenu case final onMenu?)
                  _ChannelMenuButton(palette: p, name: name, onMenu: onMenu)
                else
                  const SizedBox(width: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Một phòng nghe. Phòng đang có trạm radio hoặc bot mở nhạc hiện đủ chi tiết.
class _VoiceRoomCard extends StatelessWidget {
  const _VoiceRoomCard({
    required this.controller,
    required this.palette,
    required this.serverId,
    required this.channel,
    required this.screenSharing,
    required this.onJoin,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String serverId;
  final SpyJamChannelDto channel;
  final bool screenSharing;
  final ValueChanged<String> onJoin;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final meta = c.channelMetaFor(serverId, channel);
    final station = (meta?.isRadio ?? false) ? meta : null;
    final botPlaying =
        !c.activeRadioIsStation &&
        (c.activeRadioStreamUrl ?? '').isNotEmpty &&
        c.activeRadioVoiceRoomName == channel.name;
    final botName = c.activeRadioBotName ?? 'Rhythm';
    final joined = c.inVoiceCall && c.voiceRoomName == channel.name;
    final playing = station != null || botPlaying;
    final subtitle = [
      if (joined) tr('Bạn đang ở đây', 'You are here'),
      if (station != null)
        tr(
          '${station.resolvedBotName} đang phát',
          '${station.resolvedBotName} is playing',
        )
      else if (botPlaying)
        tr('$botName đang phát', '$botName is playing'),
    ].join(', ');

    void join() {
      if (station != null) unawaited(c.tuneIntoRadioChannel(channel));
      onJoin(channel.name);
    }

    void openBotMenu(TapDownDetails d) => _showDiscordEntityContextMenu(
      context,
      globalPosition: d.globalPosition,
      controller: c,
      palette: p,
      id: station != null ? (station.djBotId ?? channel.id) : 'bot_rhythm',
      displayName: station?.resolvedBotName ?? botName,
      isBot: true,
      inVoice: true,
      isStationBot: station != null,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GestureDetector(
        onSecondaryTapDown: playing ? openBotMenu : null,
        child: Material(
          color: p.surfaceElevated,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(
              color: joined ? p.accent : p.border,
              width: joined ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: join,
            child: Padding(
              padding: EdgeInsets.all(playing ? 12 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _SpyAvatar(
                        palette: p,
                        name: channel.name,
                        url: station?.botAvatar,
                        icon: playing
                            ? Icons.graphic_eq_rounded
                            : Icons.headphones_rounded,
                        size: playing ? 52 : 44,
                        ringColor: playing || joined ? p.accent : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              channel.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                            if (subtitle.isNotEmpty)
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: p.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (joined && screenSharing)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Tooltip(
                            message: tr(
                              'Đang chia sẻ màn hình',
                              'Sharing screen',
                            ),
                            child: Icon(
                              Icons.screen_share_rounded,
                              size: 20,
                              color: p.accent,
                            ),
                          ),
                        ),
                      if (c.canManageServer(serverId))
                        _ChannelMenuButton(
                          palette: p,
                          name: channel.name,
                          onMenu: (anchor) =>
                              _showChannelMenu(anchor, c, p, channel),
                        ),
                    ],
                  ),
                  _RoomListeners(
                    controller: c,
                    palette: p,
                    serverId: serverId,
                    channelId: channel.id,
                    padding: EdgeInsets.fromLTRB(
                      playing ? 0 : 8,
                      8,
                      0,
                      playing ? 0 : 4,
                    ),
                  ),
                  if (playing) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (station != null)
                          _RoundButton(
                            palette: p,
                            icon: Icons.tune_rounded,
                            tooltip: tr(
                              'Chỉnh sửa trạm Radio',
                              'Edit radio station',
                            ),
                            onTap: () => _showEditRadioStationDialog(
                              context,
                              c,
                              serverId: serverId,
                              channel: channel,
                              meta: station,
                            ),
                            filled: false,
                          ),
                        const Spacer(),
                        SpyPillButton(
                          palette: p,
                          label: joined
                              ? tr('Mở phòng', 'Open room')
                              : tr('Vào phòng', 'Join room'),
                          onTap: join,
                          primary: !joined,
                          height: 44,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ảnh đại diện những người đang ở trong phòng. Phòng trống thì không hiện gì.
class _RoomListeners extends StatelessWidget {
  const _RoomListeners({
    required this.controller,
    required this.palette,
    required this.serverId,
    required this.channelId,
    required this.padding,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String serverId;
  final String channelId;
  final EdgeInsets padding;

  /// Số ảnh hiện ra, còn lại gộp thành "+N".
  static const int shown = 5;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller.voiceRoom,
    builder: (_, _) {
      final people = controller.listenersIn(serverId, channelId);
      if (people.isEmpty) return const SizedBox.shrink();
      final rest = people.length - shown;
      return Padding(
        padding: padding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final person in people.take(shown))
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Tooltip(
                  message: person.name,
                  child: _SpyAvatar(
                    palette: palette,
                    name: person.name,
                    url: person.avatarUrl,
                    size: 28,
                  ),
                ),
              ),
            if (rest > 0)
              Tooltip(
                message: [for (final person in people.skip(shown)) person.name]
                    .join(', '),
                child: Text(
                  '+$rest',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: palette.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _VoiceProfileCard extends StatefulWidget {
  const _VoiceProfileCard({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_VoiceProfileCard> createState() => _VoiceProfileCardState();
}

class _VoiceProfileCardState extends State<_VoiceProfileCard> {
  final LayerLink _profileLink = LayerLink();
  final LayerLink _statusLink = LayerLink();
  OverlayEntry? _popoverEntry;
  Timer? _statusHideTimer;
  bool _hoveringProfile = false;
  bool _showStatusChoices = false;
  bool _hoveringStatusTrigger = false;
  bool _hoveringStatusMenu = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant _VoiceProfileCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  void _onControllerChanged() {
    if (_popoverEntry != null &&
        widget.controller.section != NavSection.spyjam) {
      _closePopover();
    }
  }

  @override
  void deactivate() {
    _closePopover();
    super.deactivate();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _closePopover();
    super.dispose();
  }

  void _closePopover() {
    _statusHideTimer?.cancel();
    _statusHideTimer = null;
    _hoveringStatusTrigger = false;
    _hoveringStatusMenu = false;
    _popoverEntry?.remove();
    _popoverEntry = null;
    _showStatusChoices = false;
  }

  Color _presenceColor(String status) => switch (status) {
    'idle' => const Color(0xFFF59E0B),
    'dnd' => const Color(0xFFEF4444),
    'invisible' => const Color(0xFF6B7280),
    _ => const Color(0xFF10B981),
  };

  String _presenceLabel(String status) => switch (status) {
    'idle' => tr('Vắng mặt', 'Away'),
    'dnd' => tr('Không làm phiền', 'Do not disturb'),
    'invisible' => tr('Ẩn', 'Invisible'),
    _ => tr('Trực tuyến', 'Online'),
  };

  void _togglePopover(BuildContext context) {
    if (_popoverEntry != null) {
      _closePopover();
      return;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final c = widget.controller;
    final p = widget.palette;
    final opaqueSurface = p.dialogSurface;
    final opaqueAvatarBg = p.isLight
        ? const Color(0xFFEFF3F8)
        : const Color(0xFF1C2030);
    final name =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : tr('Khách', 'Guest');
    final handle = c.profileUsername.trim().isNotEmpty
        ? c.profileUsername.trim()
        : name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final thoughtText = c.profileThought.trim().isNotEmpty
        ? c.profileThought.trim()
        : handle;
    final bannerHex =
        _parseSpyJamHexColor(c.profileBannerColor) ?? const Color(0xFF1E293B);

    _popoverEntry = OverlayEntry(
      builder: (overlayCtx) {
        return StatefulBuilder(
          builder: (ctx, setOverlayState) {
            final status = c.spyPresenceStatus;
            void showStatusFlyout() {
              _statusHideTimer?.cancel();
              _statusHideTimer = null;
              if (!_showStatusChoices && _popoverEntry != null) {
                setOverlayState(() => _showStatusChoices = true);
              }
            }

            void scheduleHideStatusFlyout() {
              _statusHideTimer?.cancel();
              _statusHideTimer = Timer(const Duration(milliseconds: 180), () {
                if (_popoverEntry == null) return;
                if (!_hoveringStatusTrigger &&
                    !_hoveringStatusMenu &&
                    _showStatusChoices) {
                  setOverlayState(() => _showStatusChoices = false);
                }
              });
            }

            return Stack(
              children: [
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (_) => _closePopover(),
                  ),
                ),
                Positioned(
                  width: 288,
                  child: CompositedTransformFollower(
                    link: _profileLink,
                    showWhenUnlinked: false,
                    targetAnchor: Alignment.topLeft,
                    followerAnchor: Alignment.bottomLeft,
                    offset: const Offset(0, -10),
                    child: Material(
                      color: Colors.transparent,
                      child: SpyGrainEntrance(
                        grain: p.textPrimary,
                        front: p.accent,
                        child: Container(
                          decoration: BoxDecoration(
                            color: opaqueSurface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: p.borderStrong),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.55),
                                blurRadius: 28,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  SizedBox(
                                    height: 92,
                                    width: double.infinity,
                                    child: _buildSpyJamBannerImage(
                                      c.profileBannerPath,
                                      fallback: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [
                                              bannerHex,
                                              Color.lerp(
                                                bannerHex,
                                                p.accent,
                                                0.35,
                                              )!,
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 14,
                                    bottom: -30,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          width: 62,
                                          height: 62,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: opaqueAvatarBg,
                                            border: Border.all(
                                              color: opaqueSurface,
                                              width: 3.5,
                                            ),
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          alignment: Alignment.center,
                                          child: ClipOval(
                                            child: SizedBox.expand(
                                              child: _buildSpyJamAvatarImage(
                                                c.profileAvatarPath,
                                                size: 62,
                                                fallback: Center(
                                                  child: Text(
                                                    name.isEmpty
                                                        ? '?'
                                                        : name[0].toUpperCase(),
                                                    style: TextStyle(
                                                      fontSize: 22,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: p.accent,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          right: 2,
                                          bottom: 2,
                                          child: Container(
                                            width: 12,
                                            height: 12,
                                            decoration: BoxDecoration(
                                              color: _presenceColor(status),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: opaqueSurface,
                                                width: 2,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Positioned(
                                    left: 86,
                                    bottom: -24,
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        maxWidth: 184,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.isLight
                                            ? const Color(0xFFF1F5F9)
                                            : const Color(0xFF1E202B),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        border: Border.all(color: p.border),
                                      ),
                                      child: Text(
                                        thoughtText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  38,
                                  14,
                                  14,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      handle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Container(
                                      decoration: BoxDecoration(
                                        color: p.isLight
                                            ? p.surfaceElevated
                                            : const Color(0xFF171923),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: p.border),
                                      ),
                                      child: Column(
                                        children: [
                                          InkWell(
                                            onTap: () {
                                              _closePopover();
                                              showSpyJamProfileEditorDialog(
                                                context,
                                                c,
                                              );
                                            },
                                            borderRadius:
                                                const BorderRadius.vertical(
                                                  top: Radius.circular(10),
                                                ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 9,
                                                  ),
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons.edit_outlined,
                                                    size: 14,
                                                    color: p.textSecondary,
                                                  ),
                                                  const SizedBox(width: 9),
                                                  Text(
                                                    tr(
                                                      'Sửa Hồ Sơ',
                                                      'Edit profile',
                                                    ),
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: p.textPrimary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          Divider(height: 1, color: p.border),
                                          CompositedTransformTarget(
                                            link: _statusLink,
                                            child: MouseRegion(
                                              onEnter: (_) {
                                                _hoveringStatusTrigger = true;
                                                showStatusFlyout();
                                              },
                                              onExit: (_) {
                                                _hoveringStatusTrigger = false;
                                                scheduleHideStatusFlyout();
                                              },
                                              child: InkWell(
                                                onTap: () => setOverlayState(
                                                  () => _showStatusChoices =
                                                      !_showStatusChoices,
                                                ),
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                      bottom: Radius.circular(
                                                        10,
                                                      ),
                                                    ),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                        vertical: 9,
                                                      ),
                                                  child: Row(
                                                    children: [
                                                      Container(
                                                        width: 9,
                                                        height: 9,
                                                        decoration:
                                                            BoxDecoration(
                                                              color:
                                                                  _presenceColor(
                                                                    status,
                                                                  ),
                                                              shape: BoxShape
                                                                  .circle,
                                                            ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(
                                                        child: Text(
                                                          _presenceLabel(
                                                            status,
                                                          ),
                                                          style: TextStyle(
                                                            fontSize: 12,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color:
                                                                p.textPrimary,
                                                          ),
                                                        ),
                                                      ),
                                                      Icon(
                                                        Icons
                                                            .chevron_right_rounded,
                                                        size: 16,
                                                        color:
                                                            _showStatusChoices
                                                            ? p.textPrimary
                                                            : p.textMuted,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Container(
                                      decoration: BoxDecoration(
                                        color: p.isLight
                                            ? p.surfaceElevated
                                            : const Color(0xFF171923),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: p.border),
                                      ),
                                      child: InkWell(
                                        onTap: () {
                                          final idToCopy =
                                              c.authSession.userId
                                                  .trim()
                                                  .isNotEmpty
                                              ? c.authSession.userId.trim()
                                              : handle;
                                          Clipboard.setData(
                                            ClipboardData(text: idToCopy),
                                          );
                                          _closePopover();
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                tr(
                                                  'Đã sao chép ID người dùng.',
                                                  'User ID copied.',
                                                ),
                                                style: TextStyle(fontSize: 12),
                                              ),
                                              duration: Duration(seconds: 2),
                                            ),
                                          );
                                        },
                                        borderRadius: BorderRadius.circular(10),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 9,
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.copy_rounded,
                                                size: 14,
                                                color: p.textSecondary,
                                              ),
                                              const SizedBox(width: 9),
                                              Text(
                                                tr(
                                                  'Sao chép ID Người Dùng',
                                                  'Copy user ID',
                                                ),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: p.textPrimary,
                                                ),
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
                        ),
                      ),
                    ),
                  ),
                ),
                if (_showStatusChoices)
                  Positioned(
                    width: 196,
                    child: CompositedTransformFollower(
                      link: _statusLink,
                      showWhenUnlinked: false,
                      targetAnchor: Alignment.topRight,
                      followerAnchor: Alignment.topLeft,
                      offset: const Offset(8, -4),
                      child: MouseRegion(
                        onEnter: (_) {
                          _hoveringStatusMenu = true;
                          showStatusFlyout();
                        },
                        onExit: (_) {
                          _hoveringStatusMenu = false;
                          scheduleHideStatusFlyout();
                        },
                        child: Material(
                          color: Colors.transparent,
                          child: Container(
                            decoration: BoxDecoration(
                              color: opaqueSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.borderStrong),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.52),
                                  blurRadius: 20,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final opt in [
                                    ('online', tr('Trực tuyến', 'Online')),
                                    ('idle', tr('Vắng mặt', 'Away')),
                                    (
                                      'dnd',
                                      tr('Không làm phiền', 'Do not disturb'),
                                    ),
                                    ('invisible', tr('Ẩn', 'Invisible')),
                                  ])
                                    InkWell(
                                      onTap: () {
                                        c.setSpyPresenceStatus(opt.$1);
                                        setOverlayState(() {
                                          _hoveringStatusMenu = false;
                                          _hoveringStatusTrigger = false;
                                          _showStatusChoices = false;
                                        });
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 8,
                                              height: 8,
                                              decoration: BoxDecoration(
                                                color: _presenceColor(opt.$1),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            const SizedBox(width: 9),
                                            Expanded(
                                              child: Text(
                                                opt.$2,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: status == opt.$1
                                                      ? p.textPrimary
                                                      : p.textSecondary,
                                                  fontWeight: status == opt.$1
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                            if (status == opt.$1)
                                              Icon(
                                                Icons.check_rounded,
                                                size: 14,
                                                color: p.accent,
                                              ),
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
                  ),
              ],
            );
          },
        );
      },
    );
    overlay.insert(_popoverEntry!);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final name =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : tr('Khách', 'Guest');
    final handle = c.profileUsername.trim().isNotEmpty
        ? c.profileUsername.trim()
        : name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final thought = c.profileThought.trim().isNotEmpty
        ? c.profileThought.trim()
        : _presenceLabel(c.spyPresenceStatus);
    final micHint = c.micHint;

    final card = CompositedTransformTarget(
      link: _profileLink,
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: tr(
                'Mở hồ sơ và đổi trạng thái',
                'Open profile and change status',
              ),
              waitDuration: const Duration(milliseconds: 500),
              child: InkWell(
                onTap: () => _togglePopover(context),
                onHover: (hovering) =>
                    setState(() => _hoveringProfile = hovering),
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      _SpyAvatar(
                        palette: p,
                        name: name,
                        url: c.profileAvatarPath,
                        status: c.spyPresenceStatus,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              _hoveringProfile ? '@$handle' : thought,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _RoundButton(
            palette: p,
            icon: c.micMuted ? Icons.mic_off_rounded : Icons.mic_none_rounded,
            tooltip: [
              c.micMuted
                  ? tr('Bật Mic', 'Unmute mic')
                  : tr('Tắt Mic', 'Mute mic'),
              ?micHint,
            ].join('\n'),
            onTap: c.toggleMicMute,
            filled: false,
            color: c.micMuted ? p.danger : null,
          ),
          _RoundButton(
            palette: p,
            icon: Icons.tune_rounded,
            tooltip: tr('Cài đặt Thoại & Video', 'Voice and video settings'),
            onTap: () => showVoiceVideoSettingsDialog(context, c),
            filled: false,
          ),
        ],
      ),
    );
    // Chưa vào phòng thì chỉ nói khi rê chuột vào nút mic.
    if (micHint == null || !c.inVoiceCall) return card;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        Text(
          micHint,
          textAlign: TextAlign.end,
          style: TextStyle(fontSize: 13, color: p.textSecondary),
        ),
      ],
    );
  }
}

/// Phần đầu trang máy chủ trên điện thoại: tên, phòng đang mở nhạc và các kênh.

