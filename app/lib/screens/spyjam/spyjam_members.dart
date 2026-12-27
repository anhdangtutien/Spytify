part of '../spyjam_screen.dart';

class _MemberSidebar extends StatelessWidget {
  const _MemberSidebar({
    required this.controller,
    required this.palette,
    this.fullWidth = false,
    this.onMessageMember,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final bool fullWidth;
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
        : tr('Khách', 'Guest');
    final hasRealMembers = c.spyMembers.isNotEmpty;
    final onlineMembers = <SpyJamMember>[];
    final offlineMembers = <SpyJamMember>[];
    if (hasRealMembers) {
      for (final m in c.spyMembers) {
        if (m.isOnline) {
          onlineMembers.add(m);
        } else {
          offlineMembers.add(m);
        }
      }
      final hasSelf = c.spyMembers.any(
        (m) =>
            (c.authSession.authenticated &&
                c.authSession.userId.isNotEmpty &&
                m.id == c.authSession.userId) ||
            m.displayName.toLowerCase() == selfName.toLowerCase(),
      );
      if (!hasSelf && c.authSession.authenticated) {
        onlineMembers.insert(
          0,
          SpyJamMember(
            id: c.authSession.userId,
            username: selfName.toLowerCase().replaceAll(RegExp(r'\s+'), ''),
            displayName: selfName,
            roleLabel: c.activeServerId == 'srv_spytify_official'
                ? null
                : 'chủ',
            isOnline: true,
          ),
        );
      }
    }
    if (!hasRealMembers &&
        !names.any((e) => e.toLowerCase() == selfName.toLowerCase())) {
      names.insert(0, selfName);
    }
    final others = names
        .where((n) => n.toLowerCase() != selfName.toLowerCase())
        .toList();
    final bots = [
      for (final bot in c.musicBotsOf(c.activeServerId))
        _memberRow(
          context,
          p,
          id: bot.id,
          icon: bot.avatarUrl == null ? Icons.graphic_eq_rounded : null,
          avatarUrl: bot.avatarUrl,
          name: bot.name,
          subtitle: tr(
            'Bot nhạc, gõ ${bot.prefix} để gọi',
            'Music bot, type ${bot.prefix} to call it',
          ),
          tags: kRhythmBotTags,
          online: true,
          isBot: true,
        ),
    ];

    return SizedBox(
      width: fullWidth ? double.infinity : 256,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                fullWidth ? 16 : 8,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                _memberSectionTitle(p, tr('Đang online', 'Online')),
                if (hasRealMembers) ...[
                  for (final m in onlineMembers)
                    _memberRow(
                      context,
                      p,
                      id: m.id,
                      initial: m.displayName,
                      name: m.displayName,
                      avatarUrl: m.avatarUrl,
                      bannerUrl: m.bannerUrl,
                      bannerColor: m.bannerColor,
                      bio: m.bio,
                      roleLabel: m.roleLabel,
                      handleOverride: m.username,
                      tags: m.tags,
                      online: true,
                      status: controller.memberStatusFor(
                        m.id,
                        username: m.username,
                      ),
                      subtitle: () {
                        final peer = controller.peerPresenceFor(
                          m.id,
                          username: m.username,
                        );
                        if (peer?.listening != null &&
                            peer!.listening!.trim().isNotEmpty) {
                          return tr(
                            'Nghe ${peer.listening!.trim()}',
                            'Listening to ${peer.listening!.trim()}',
                          );
                        }
                        if (m.thought != null && m.thought!.trim().isNotEmpty) {
                          return m.thought!.trim();
                        }
                        return null;
                      }(),
                      isSelf:
                          (controller.authSession.authenticated &&
                              controller.authSession.userId.isNotEmpty &&
                              m.id == controller.authSession.userId) ||
                          m.displayName.toLowerCase() == selfName.toLowerCase(),
                    ),
                  ...bots,
                  if (offlineMembers.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _memberSectionTitle(
                      p,
                      tr(
                        'Ngoại tuyến, ${offlineMembers.length}',
                        'Offline, ${offlineMembers.length}',
                      ),
                    ),
                    for (final m in offlineMembers)
                      _memberRow(
                        context,
                        p,
                        id: m.id,
                        initial: m.displayName,
                        name: m.displayName,
                        avatarUrl: m.avatarUrl,
                        bannerUrl: m.bannerUrl,
                        bannerColor: m.bannerColor,
                        bio: m.bio,
                        roleLabel: m.roleLabel,
                        handleOverride: m.username,
                        tags: m.tags,
                        isSelf:
                            (controller.authSession.authenticated &&
                                controller.authSession.userId.isNotEmpty &&
                                m.id == controller.authSession.userId) ||
                            m.displayName.toLowerCase() ==
                                selfName.toLowerCase(),
                      ),
                  ],
                ] else ...[
                  _memberRow(
                    context,
                    p,
                    id: controller.authSession.userId.isNotEmpty
                        ? controller.authSession.userId
                        : 'usr_me',
                    initial: selfName,
                    name: selfName,
                    avatarUrl: controller.profileAvatarPath,
                    bannerUrl: controller.profileBannerPath,
                    online: true,
                    isSelf: true,
                  ),
                  ...bots,
                  if (others.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _memberSectionTitle(
                      p,
                      tr(
                        'Ngoại tuyến, ${others.length}',
                        'Offline, ${others.length}',
                      ),
                    ),
                    for (final name in others)
                      _memberRow(
                        context,
                        p,
                        id: name.toLowerCase().replaceAll(RegExp(r'\s+'), '_'),
                        initial: name,
                        name: name,
                      ),
                  ],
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
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Text(label, style: spyDisplayStyle(p, size: 20)),
    );
  }

  Widget _memberRow(
    BuildContext context,
    SpyPalette p, {
    String? id,
    String? initial,
    IconData? icon,
    String? avatarUrl,
    String? bannerUrl,
    String? bannerColor,
    String? bio,
    String? roleLabel,
    String? handleOverride,
    List<SpyJamTag> tags = const [],
    required String name,
    String? subtitle,
    bool online = false,
    String status = 'online',
    bool isBot = false,
    bool isSelf = false,
  }) {
    final handle = (handleOverride != null && handleOverride.trim().isNotEmpty)
        ? handleOverride.trim()
        : name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final rowBody = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      child: Row(
        children: [
          _SpyAvatar(
            palette: p,
            name: initial ?? name,
            url: avatarUrl,
            icon: icon,
            dimmed: !online,
            status: online && !isBot ? status : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: online ? p.textPrimary : p.textMuted,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (roleLabel != null && roleLabel.isNotEmpty) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          trRole(roleLabel),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    final entityId = (id != null && id.isNotEmpty) ? id : handle;
    final openProfile = isBot
        ? null
        : () => showMemberProfileDialog(
            context,
            controller,
            name: name,
            handle: handle,
            role: _roleName(roleLabel),
            onMessage: () => onMessageMember?.call(name),
          );
    return _MemberHoverRow(
      palette: p,
      name: name,
      handle: handle,
      initial: initial,
      icon: icon,
      avatarUrl: avatarUrl,
      bannerUrl: bannerUrl,
      bannerColor: bannerColor,
      bio: bio,
      roleLabel: roleLabel,
      subtitle: subtitle,
      tags: tags,
      online: online,
      isBot: isBot,
      onTap: openProfile,
      onSecondaryTapDown: (d) => _showDiscordEntityContextMenu(
        context,
        globalPosition: d.globalPosition,
        controller: controller,
        palette: p,
        id: entityId,
        displayName: name,
        isBot: isBot,
        isSelf: isSelf,
        onOpenProfile: openProfile,
        onMessage: (!isBot && !isSelf && onMessageMember != null)
            ? () => onMessageMember!(name)
            : null,
      ),
      child: rowBody,
    );
  }
}

class _MemberHoverRow extends StatefulWidget {
  const _MemberHoverRow({
    required this.palette,
    required this.name,
    required this.handle,
    required this.child,
    this.initial,
    this.icon,
    this.avatarUrl,
    this.bannerUrl,
    this.bannerColor,
    this.bio,
    this.roleLabel,
    this.subtitle,
    this.tags = const [],
    this.online = false,
    this.isBot = false,
    this.onTap,
    this.onSecondaryTapDown,
  });

  final SpyPalette palette;
  final String name;
  final String handle;
  final Widget child;
  final ValueChanged<TapDownDetails>? onSecondaryTapDown;
  final String? initial;
  final IconData? icon;
  final String? avatarUrl;
  final String? bannerUrl;
  final String? bannerColor;
  final String? bio;
  final String? roleLabel;
  final String? subtitle;
  final List<SpyJamTag> tags;
  final bool online;
  final bool isBot;
  final VoidCallback? onTap;

  @override
  State<_MemberHoverRow> createState() => _MemberHoverRowState();
}

class _MemberHoverRowState extends State<_MemberHoverRow> {
  OverlayEntry? _entry;
  bool _hovered = false;
  Timer? _showTimer;

  @override
  void deactivate() {
    _showTimer?.cancel();
    _hovered = false;
    _removeCard();
    super.deactivate();
  }

  @override
  void dispose() {
    _showTimer?.cancel();
    _removeCard();
    super.dispose();
  }

  void _removeCard() {
    _entry?.remove();
    _entry = null;
  }

  void _scheduleShow() {
    _showTimer?.cancel();
    _showTimer = Timer(const Duration(milliseconds: 160), () {
      if (!mounted || !_hovered) return;
      _showCard();
    });
  }

  void _showCard() {
    if (_entry != null) return;
    final overlay = Overlay.maybeOf(context);
    final row = context.findRenderObject() as RenderBox?;
    if (overlay == null || row == null) return;
    final anchor =
        row.localToGlobal(
          Offset.zero,
          ancestor: overlay.context.findRenderObject(),
        ) &
        row.size;
    final p = widget.palette;
    final opaqueSurface = p.dialogSurface;
    final opaqueAvatarBg = p.isLight
        ? const Color(0xFFEFF3F8)
        : const Color(0xFF1C2030);
    final customBannerColor = _parseSpyJamHexColor(widget.bannerColor);
    final bannerFallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            (customBannerColor ?? p.accent).withValues(alpha: 0.72),
            const Color(0xFF1A1D29),
          ],
        ),
      ),
    );
    final cleanBio = widget.bio?.trim();

    _entry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: IgnorePointer(
          child: CustomSingleChildLayout(
            delegate: _HoverCardLayout(anchor),
            child: Material(
              color: Colors.transparent,
              child: SpyGrainEntrance(
                grain: p.textPrimary,
                front: p.accent,
                child: Container(
                  decoration: BoxDecoration(
                    color: opaqueSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: p.isLight
                          ? p.borderStrong
                          : Colors.white.withValues(alpha: 0.12),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: p.isLight ? 0.18 : 0.62,
                        ),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          SizedBox(
                            height: 100,
                            width: double.infinity,
                            child: _buildSpyJamBannerImage(
                              widget.bannerUrl,
                              fallback: bannerFallback,
                            ),
                          ),
                          Positioned(
                            top: 8,
                            right: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.2),
                                ),
                              ),
                              child: Text(
                                widget.isBot
                                    ? tr('Bot nhạc', 'Music bot')
                                    : _roleName(widget.roleLabel),
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 14,
                            bottom: -32,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: widget.isBot
                                        ? Color.alphaBlend(
                                            p.accent.withValues(alpha: 0.22),
                                            opaqueAvatarBg,
                                          )
                                        : opaqueAvatarBg,
                                    border: Border.all(
                                      color: opaqueSurface,
                                      width: 3.5,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  alignment: Alignment.center,
                                  child: widget.icon != null
                                      ? Icon(
                                          widget.icon,
                                          size: 26,
                                          color: p.accent,
                                        )
                                      : ClipOval(
                                          child: SizedBox.expand(
                                            child: _buildSpyJamAvatarImage(
                                              widget.avatarUrl,
                                              size: 64,
                                              fallback: Center(
                                                child: Text(
                                                  (widget.initial ??
                                                              widget.name)
                                                          .isEmpty
                                                      ? '?'
                                                      : (widget.initial ??
                                                                widget.name)
                                                            .substring(0, 1)
                                                            .toUpperCase(),
                                                  style: TextStyle(
                                                    fontSize: 20,
                                                    fontWeight: FontWeight.w800,
                                                    color: widget.online
                                                        ? p.accent
                                                        : p.textPrimary,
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
                                      color: widget.online || widget.isBot
                                          ? const Color(0xFF10B981)
                                          : p.textMuted,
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
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 38, 14, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              '@${widget.handle}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                            if (cleanBio != null && cleanBio.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                cleanBio,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.38,
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                            if (widget.tags.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 5,
                                runSpacing: 5,
                                children: [
                                  for (final tag in widget.tags)
                                    Builder(
                                      builder: (_) {
                                        final c =
                                            _parseSpyJamHexColor(tag.color) ??
                                            p.accent;
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                            border: Border.all(
                                              color: c.withValues(alpha: 0.42),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (tag.icon != null &&
                                                  tag.icon!.isNotEmpty) ...[
                                                Text(
                                                  tag.icon!,
                                                  style: const TextStyle(
                                                    fontSize: 9.5,
                                                  ),
                                                ),
                                                const SizedBox(width: 3),
                                              ] else ...[
                                                Container(
                                                  width: 5,
                                                  height: 5,
                                                  decoration: BoxDecoration(
                                                    color: c,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                              ],
                                              Text(
                                                tag.name,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                  color: c,
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      widget.isBot
                                          ? tr('BOT NHẠC', 'MUSIC BOT')
                                          : (widget.subtitle ??
                                                (widget.online
                                                    ? tr('Trực tuyến', 'Online')
                                                    : tr(
                                                        'Ngoại tuyến',
                                                        'Offline',
                                                      ))),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.accent,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  widget.isBot
                                      ? tr('Sẵn sàng', 'Ready')
                                      : tr('Bấm để xem', 'Click to view'),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: p.textMuted,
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
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_entry!);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) {
        setState(() => _hovered = true);
        _scheduleShow();
      },
      onExit: (_) {
        _showTimer?.cancel();
        setState(() => _hovered = false);
        _removeCard();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: widget.onSecondaryTapDown == null
            ? null
            : (d) {
                _showTimer?.cancel();
                _removeCard();
                widget.onSecondaryTapDown!(d);
              },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: _hovered
                ? (p.isLight
                      ? const Color(0x0A000000)
                      : const Color(0x0FFFFFFF))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: widget.onTap == null
              ? widget.child
              : InkWell(
                  onTap: () {
                    _removeCard();
                    widget.onTap?.call();
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: widget.child,
                ),
        ),
      ),
    );
  }
}

/// Đặt thẻ hồ sơ bên trái dòng [anchor], luôn nằm gọn trong cửa sổ.
class _HoverCardLayout extends SingleChildLayoutDelegate {
  const _HoverCardLayout(this.anchor);

  final Rect anchor;

  static const double _edge = 8;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: 300,
        maxWidth: 300,
        maxHeight: constraints.maxHeight - _edge * 2,
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    double fit(double value, double room) =>
        value.clamp(_edge, math.max(_edge, room - _edge)).toDouble();
    return Offset(
      fit(anchor.left - 10 - child.width, size.width - child.width),
      fit(anchor.center.dy - child.height / 2, size.height - child.height),
    );
  }

  @override
  bool shouldRelayout(_HoverCardLayout old) => old.anchor != anchor;
}
