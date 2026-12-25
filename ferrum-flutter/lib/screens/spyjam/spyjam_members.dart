part of '../spyjam_screen.dart';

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
        : 'Khách';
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
    final total = hasRealMembers
        ? (onlineMembers.length + offlineMembers.length + 1)
        : (names.length + 1); // + bot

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
                  id: 'bot_rhythm',
                  icon: Icons.music_note_rounded,
                  name: 'Rhythm',
                  subtitle: 'Sẵn sàng nhận lệ',
                  tags: kRhythmBotTags,
                  isBot: true,
                ),
                const SizedBox(height: 14),
                if (hasRealMembers) ...[
                  _memberSectionTitle(p, 'TRỰC TUYẾN — ${onlineMembers.length}'),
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
                          return '🎵 ${peer.listening!.trim()}';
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
                  if (offlineMembers.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _memberSectionTitle(
                      p,
                      'NGOẠI TUYẾN — ${offlineMembers.length}',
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
                  _memberSectionTitle(p, 'TRỰC TUYẾN — 1'),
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
                  if (others.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _memberSectionTitle(p, 'NGOẠI TUYẾN — ${others.length}'),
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
    final handle =
        (handleOverride != null && handleOverride.trim().isNotEmpty)
        ? handleOverride.trim()
        : name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final fallbackAvatarText = Text(
      (initial ?? name).isEmpty
          ? '?'
          : (initial ?? name).substring(0, 1).toUpperCase(),
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: online ? p.accent : p.textSecondary,
      ),
    );
    final rowBody = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isBot
                      ? p.accent.withValues(alpha: 0.18)
                      : p.surfaceElevated,
                  border: Border.all(color: p.border),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: icon != null
                    ? Icon(icon, size: 15, color: p.accent)
                    : SizedBox.expand(
                        child: _buildSpyJamAvatarImage(
                          avatarUrl,
                          size: 32,
                          fallback: Center(child: fallbackAvatarText),
                        ),
                      ),
              ),
              if (online && !isBot)
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: switch (status) {
                        'idle' => const Color(0xFFF59E0B),
                        'dnd' => const Color(0xFFEF4444),
                        _ => const Color(0xFF10B981),
                      },
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: p.isLight
                            ? Colors.white
                            : const Color(0xFF0B0B0B),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 9),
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
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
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
                          color: switch (roleLabel) {
                            'CHỦ' => const Color(0x26F59E0B),
                            'MOD' => const Color(0x2494A3B8),
                            _ => p.accent.withValues(alpha: 0.18),
                          },
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: switch (roleLabel) {
                              'CHỦ' => const Color(0x66F59E0B),
                              'MOD' => const Color(0x4D94A3B8),
                              _ => p.accent.withValues(alpha: 0.4),
                            },
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          roleLabel,
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: switch (roleLabel) {
                              'CHỦ' => const Color(0xFFF59E0B),
                              'MOD' => const Color(0xFFCBD5E1),
                              _ => p.accent,
                            },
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
                    style: TextStyle(fontSize: 10.5, color: p.textMuted),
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
              p,
              name: name,
              handle: handle,
              role: switch (roleLabel) {
                'CHỦ' => 'Chủ server',
                'MOD' => 'Mod',
                'ADMIN' => 'Admin',
                _ => 'Thành viên',
              },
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
  final LayerLink _link = LayerLink();
  OverlayEntry? _entry;
  bool _hovered = false;
  Timer? _showTimer;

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
    if (overlay == null) return;
    final p = widget.palette;
    final opaqueSurface = p.isLight ? Colors.white : const Color(0xFF12131B);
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
      builder: (_) => Positioned(
        width: 300,
        child: CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.centerLeft,
          followerAnchor: Alignment.centerRight,
          offset: const Offset(-10, 0),
          child: IgnorePointer(
            child: Material(
              color: Colors.transparent,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                builder: (_, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset((1 - t) * 8, 0),
                    child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
                  ),
                ),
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
                                    ? 'Bot nhạc'
                                    : switch (widget.roleLabel) {
                                        'CHỦ' => 'Chủ server',
                                        'MOD' => 'Mod',
                                        'ADMIN' => 'Admin',
                                        _ => 'Thành viên',
                                      },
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
                                Container(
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
                                        ? 'BOT NHẠC'
                                        : (widget.subtitle ??
                                              (widget.online
                                                  ? 'Trực tuyến'
                                                  : 'Ngoại tuyến')),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.accent,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  widget.isBot ? 'Sẵn sàng' : 'Bấm để xem',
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
    return CompositedTransformTarget(
      link: _link,
      child: MouseRegion(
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
      ),
    );
  }
}
