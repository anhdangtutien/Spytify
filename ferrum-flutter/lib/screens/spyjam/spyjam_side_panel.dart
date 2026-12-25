part of '../spyjam_screen.dart';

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
                  ? (p.isLight ? Colors.white : const Color(0x14FFFFFF))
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
                    child: SpyHoverImpact(
                      scale: 1.04,
                      glowColor: p.accent,
                      glowAlpha: 0.1,
                      glowBlur: 8,
                      borderRadius: BorderRadius.circular(14),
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
              ),
              Container(width: 28, height: 1, color: p.border),
              Expanded(
                child: ReorderableListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  buildDefaultDragHandles: false,
                  itemCount: c.spyServers.length,
                  onReorderItem: (oldIndex, newIndex) =>
                      c.reorderSpyJamServers(
                        oldIndex,
                        newIndex > oldIndex ? newIndex + 1 : newIndex,
                      ),
                  proxyDecorator: (child, index, animation) {
                    return Material(
                      color: Colors.transparent,
                      elevation: 0,
                      child: Transform.scale(scale: 1.06, child: child),
                    );
                  },
                  itemBuilder: (context, idx) {
                    final srv = c.spyServers[idx];
                    return ReorderableDragStartListener(
                      key: ValueKey('srv-drag-${srv.id}'),
                      index: idx,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _ServerButton(
                          controller: c,
                          palette: p,
                          server: srv,
                          showFriends: showFriends,
                          onSelect: () => onSelectServer(srv.id),
                        ),
                      ),
                    );
                  },
                  footer: SizedBox(
                    height: 44,
                    width: double.infinity,
                    child: Center(
                      child: spyJamGlassTooltip(
                        palette: p,
                        message: 'Tạo Server Spy Jam mới',
                        hint: 'Chuột phải để tùy chọn',
                        child: SpyHoverImpact(
                          scale: 1.04,
                          glowColor: p.accent,
                          glowAlpha: 0.1,
                          glowBlur: 8,
                          borderRadius: BorderRadius.circular(20),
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
                  ),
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
    final rawUrl = server.iconUrl?.trim() ?? '';
    String? effectiveIconUrl =
        (rawUrl.startsWith('http://') ||
            rawUrl.startsWith('https://') ||
            rawUrl.startsWith('data:image/'))
        ? rawUrl
        : null;
    final isOfficial = server.id == 'srv_spytify_official';
    if (effectiveIconUrl == null && isOfficial) {
      final corpMember = widget.controller.spyMembers
          .where(
            (m) =>
                m.username.toLowerCase() == 'spytifycorp' &&
                m.avatarUrl != null &&
                m.avatarUrl!.isNotEmpty,
          )
          .firstOrNull;
      effectiveIconUrl = corpMember?.avatarUrl;
    }
    final iconTextLower = server.iconText.trim().toLowerCase();
    final isBrandMark =
        isOfficial ||
        iconTextLower == 'spy_logo' ||
        iconTextLower == 'spytify_mark';
    final fallbackIcon = isBrandMark
        ? SpyIcon(
            'spytify_mark',
            size: 22,
            color: active || hovered ? p.accent : p.textPrimary,
          )
        : Text(
            server.iconText,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: active || hovered ? p.accent : p.textPrimary,
            ),
          );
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
                    child: effectiveIconUrl != null
                        ? _buildSpyJamAvatarImage(
                            effectiveIconUrl,
                            size: 40,
                            fallback: fallbackIcon,
                          )
                        : fallbackIcon,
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
    required this.screenSharing,
    required this.onSelectTextChannel,
    required this.onSelectVoiceChannel,
    required this.onUnavailable,
    required this.onOpenSettings,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final SpyJamServerDto? server;
  final bool screenSharing;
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
                    Builder(
                      builder: (context) {
                        final meta = c.channelMetaFor(
                          server?.id ?? ch.serverId,
                          ch,
                        );
                        final isRadio = meta?.isRadio ?? false;
                        final inThisRoom =
                            c.inVoiceCall && c.voiceRoomName == ch.name;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _ChannelRow(
                              palette: p,
                              name: ch.name,
                              icon: isRadio
                                  ? Icons.sensors_rounded
                                  : Icons.volume_up_rounded,
                              selected: inThisRoom,
                              activeDot: inThisRoom || isRadio,
                              onTap: () {
                                if (isRadio) {
                                  unawaited(c.tuneIntoRadioChannel(ch));
                                }
                                onSelectVoiceChannel(ch.name);
                              },
                            ),
                            if (isRadio && meta != null)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  1,
                                  8,
                                  5,
                                ),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onSecondaryTapDown: (d) =>
                                      _showDiscordEntityContextMenu(
                                        context,
                                        globalPosition: d.globalPosition,
                                        controller: c,
                                        palette: p,
                                        id: meta.djBotId ?? ch.id,
                                        displayName: meta.resolvedBotName,
                                        isBot: true,
                                        inVoice: true,
                                        isStationBot: true,
                                      ),
                                  child: InkWell(
                                    onTap: () {
                                      unawaited(c.tuneIntoRadioChannel(ch));
                                      onSelectVoiceChannel(ch.name);
                                    },
                                    borderRadius: BorderRadius.circular(6),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 20,
                                          height: 20,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: p.surfaceElevated,
                                            border: Border.all(
                                              color: const Color(0xFF10B981),
                                              width: 1.5,
                                            ),
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          alignment: Alignment.center,
                                          child: ClipOval(
                                            child: SizedBox.expand(
                                              child: _buildSpyJamAvatarImage(
                                                meta.botAvatar,
                                                size: 20,
                                                fallback: Center(
                                                  child: Icon(
                                                    Icons.music_note_rounded,
                                                    size: 11,
                                                    color: p.accent,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 7),
                                        Flexible(
                                          child: Text(
                                            meta.resolvedBotName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFF10B981),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 5,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: p.isLight
                                                ? p.surfaceElevated
                                                : const Color(0xFF1E222E),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            border: Border.all(color: p.border),
                                          ),
                                          child: Text(
                                            'DJ',
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.4,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const Spacer(),
                                        Tooltip(
                                          message: 'Chỉnh sửa trạm Radio',
                                          child: InkWell(
                                            onTap: () =>
                                                _showEditRadioStationDialog(
                                                  context,
                                                  c,
                                                  p,
                                                  serverId:
                                                      server?.id ?? ch.serverId,
                                                  channel: ch,
                                                  meta: meta,
                                                ),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            child: Padding(
                                              padding: const EdgeInsets.all(2),
                                              child: Icon(
                                                Icons.tune_rounded,
                                                size: 13,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    if (!c.activeRadioIsStation &&
                        c.activeRadioStreamUrl != null &&
                        c.activeRadioStreamUrl!.isNotEmpty &&
                        c.activeRadioVoiceRoomName == ch.name)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(26, 0, 8, 6),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onSecondaryTapDown: (d) =>
                              _showDiscordEntityContextMenu(
                                context,
                                globalPosition: d.globalPosition,
                                controller: c,
                                palette: p,
                                id: 'bot_rhythm',
                                displayName: c.activeRadioBotName ?? 'Rhythm',
                                isBot: true,
                                inVoice: true,
                                isStationBot: false,
                              ),
                          child: Row(
                            children: [
                              Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF10B981).withValues(
                                    alpha: 0.18,
                                  ),
                                  border: Border.all(
                                    color: const Color(0xFF10B981),
                                    width: 1.2,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.music_note_rounded,
                                  size: 10,
                                  color: Color(0xFF34D399),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  c.activeRadioBotName ?? 'Rhythm',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF34D399),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981).withValues(
                                    alpha: 0.16,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'BOT',
                                  style: TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF34D399),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (c.inVoiceCall && c.voiceRoomName == ch.name)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(26, 2, 8, 6),
                        child: Row(
                          children: [
                            ClipOval(
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: _buildSpyJamAvatarImage(
                                  c.profileAvatarPath,
                                  size: 16,
                                  fallback: ColoredBox(
                                    color: p.accent.withValues(alpha: 0.2),
                                    child: Center(
                                      child: Text(
                                        (c.authSession.displayName
                                                    .trim()
                                                    .isNotEmpty
                                                ? c.authSession.displayName
                                                      .trim()
                                                : 'Khách')
                                            .substring(0, 1)
                                            .toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.accent,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${c.authSession.displayName.trim().isNotEmpty ? c.authSession.displayName.trim() : 'Khách'} (Bạn)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (screenSharing) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDC2626),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'LIVE',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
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
                        Expanded(
                          child: InkWell(
                            onTap: () => onSelectVoiceChannel(c.voiceRoomName),
                            borderRadius: BorderRadius.circular(8),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.signal_cellular_alt_rounded,
                                  size: 14,
                                  color: p.success,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: SpyHoverImpact(
        scale: 1.015,
        glowColor: p.accent,
        glowAlpha: 0.08,
        glowBlur: 7,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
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
        ),
      ),
    );
  }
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
  void dispose() {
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
    'idle' => 'Vắng mặt',
    'dnd' => 'Không làm phiền',
    'invisible' => 'Ẩn',
    _ => 'Trực tuyến',
  };

  Widget _buildDockAvatar(FerrumController c, SpyPalette p, String name) {
    final fallback = Text(
      name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: p.accent,
      ),
    );
    final avatar = c.profileAvatarPath?.trim();
    if (avatar != null && avatar.isNotEmpty) {
      return ClipOval(
        child: _buildSpyJamAvatarImage(avatar, size: 34, fallback: fallback),
      );
    }
    return fallback;
  }

  void _togglePopover(BuildContext context) {
    if (_popoverEntry != null) {
      _closePopover();
      return;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final c = widget.controller;
    final p = widget.palette;
    final opaqueSurface = p.isLight ? Colors.white : const Color(0xFF101118);
    final opaqueAvatarBg = p.isLight
        ? const Color(0xFFEFF3F8)
        : const Color(0xFF1C2030);
    final name =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Khách';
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
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _closePopover,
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
                                                    fontWeight: FontWeight.w800,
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
                                      borderRadius: BorderRadius.circular(999),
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
                                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                                              p,
                                            );
                                          },
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                top: Radius.circular(10),
                                              ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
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
                                                  'Sửa Hồ Sơ',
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
                                                    bottom: Radius.circular(10),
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
                                                      decoration: BoxDecoration(
                                                        color: _presenceColor(
                                                          status,
                                                        ),
                                                        shape: BoxShape.circle,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: Text(
                                                        _presenceLabel(status),
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: p.textPrimary,
                                                        ),
                                                      ),
                                                    ),
                                                    Icon(
                                                      Icons
                                                          .chevron_right_rounded,
                                                      size: 16,
                                                      color: _showStatusChoices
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
                                            c.authSession.userId.trim()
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
                                          const SnackBar(
                                            content: Text(
                                              'Đã sao chép ID người dùng.',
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
                                              'Sao chép ID Người Dùng',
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
                                  for (final opt in const [
                                    ('online', 'Trực tuyến'),
                                    ('idle', 'Vắng mặt'),
                                    ('dnd', 'Không làm phiền'),
                                    ('invisible', 'Ẩn'),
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
        : 'Khách';
    final handle = c.profileUsername.trim().isNotEmpty
        ? c.profileUsername.trim()
        : name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final thought = c.profileThought.trim().isNotEmpty
        ? c.profileThought.trim()
        : 'Just vibing';
    final statusColor = _presenceColor(c.spyPresenceStatus);

    return CompositedTransformTarget(
      link: _profileLink,
      child: Container(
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
            Expanded(
              child: Tooltip(
                message: 'Bấm để mở thẻ hồ sơ & điều chỉnh trạng thái',
                waitDuration: const Duration(milliseconds: 500),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _hoveringProfile = true),
                  onExit: (_) => setState(() => _hoveringProfile = false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _togglePopover(context),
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
                                  color: statusColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: p.sidebarBg,
                                    width: 1.5,
                                  ),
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
                              ClipRect(
                                child: SizedBox(
                                  height: 15,
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 180),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    layoutBuilder:
                                        (currentChild, previousChildren) =>
                                            Stack(
                                              alignment: Alignment.centerLeft,
                                              children: [
                                                ...previousChildren,
                                                ?currentChild,
                                              ],
                                            ),
                                    transitionBuilder: (child, animation) {
                                      final isIncoming =
                                          child.key ==
                                          ValueKey(
                                            _hoveringProfile
                                                ? 'username'
                                                : 'thought',
                                          );
                                      final beginOffset = isIncoming
                                          ? const Offset(0, 1)
                                          : const Offset(0, -1);
                                      return SlideTransition(
                                        position: Tween<Offset>(
                                          begin: beginOffset,
                                          end: Offset.zero,
                                        ).animate(animation),
                                        child: FadeTransition(
                                          opacity: animation,
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: Text(
                                      _hoveringProfile ? handle : thought,
                                      key: ValueKey(
                                        _hoveringProfile
                                            ? 'username'
                                            : 'thought',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: _hoveringProfile
                                            ? p.textSecondary
                                            : p.textMuted,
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
      ),
    );
  }
}
