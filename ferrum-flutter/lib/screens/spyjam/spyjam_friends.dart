part of '../spyjam_screen.dart';

class _FriendsView extends StatefulWidget {
  const _FriendsView({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_FriendsView> createState() => _FriendsViewState();
}

class _FriendsViewState extends State<_FriendsView> {
  int _filter = 0;
  String _tab = 'Trực tuyến';
  String? _activeDmFriend;
  bool _dmCameraOn = false;
  String _autoDeleteMode = 'Tắt (Giữ vĩnh viễn)';
  final TextEditingController _dmCtrl = TextEditingController();
  final TextEditingController _addFriendCtrl = TextEditingController();
  final TextEditingController _searchFriendsCtrl = TextEditingController();
  String _addFriendQuery = '';
  String _searchQuery = '';
  String? _addFriendNotice;
  final Map<String, List<({String sender, String text, String time})>>
  _dmThreads = {};

  static const _tabs = [
    'Trực tuyến',
    'Tất cả',
    'Đang theo dõi & Lời mời',
    'Thêm bạn',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.controller.spyMembers.isEmpty) {
      unawaited(widget.controller.loadSpyJamMembers());
    }
    unawaited(widget.controller.loadCloudFollowGraph());
  }

  @override
  void dispose() {
    _dmCtrl.dispose();
    _addFriendCtrl.dispose();
    _searchFriendsCtrl.dispose();
    super.dispose();
  }

  void _selectTabIndex(int idx) {
    setState(() {
      _activeDmFriend = null;
      _filter = idx.clamp(0, _tabs.length - 1);
      _tab = _tabs[_filter];
    });
  }

  void _selectTabName(String tab) {
    final idx = _tabs.indexOf(tab);
    setState(() {
      _activeDmFriend = null;
      _tab = tab;
      if (idx >= 0) _filter = idx;
    });
  }

  void _submitFriendRequest(FerrumController c, [String? explicitUsername]) {
    final raw = (explicitUsername ?? _addFriendCtrl.text).trim();
    final clean = raw.replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    if (clean.isEmpty) {
      setState(
        () => _addFriendNotice = 'Vui lòng nhập @username hoặc tên hiển thị.',
      );
      return;
    }
    final selfUser = c.authSession.authenticated
        ? c.authSession.displayName.trim().toLowerCase()
        : '';
    if (selfUser.isNotEmpty && clean == selfUser) {
      setState(
        () => _addFriendNotice = 'Bạn không thể tự gửi lời mời cho chính mình.',
      );
      return;
    }
    final match = c.spyMembers
        .where(
          (m) =>
              m.username.toLowerCase() == clean ||
              m.displayName.toLowerCase() == clean,
        )
        .firstOrNull;
    final targetHandle = (match?.username ?? clean).toLowerCase();
    final targetLabel = match?.displayName ?? '@$targetHandle';
    if (c.spyFriendUsernames.contains(targetHandle)) {
      setState(
        () => _addFriendNotice = '$targetLabel đã có trong danh sách bạn bè.',
      );
      return;
    }
    if (c.spyPendingRequestUsernames.contains(targetHandle)) {
      setState(
        () => _addFriendNotice = 'Đã gửi lời mời đến $targetLabel trước đó.',
      );
      return;
    }
    c.sendFriendRequest(targetHandle);
    if (explicitUsername == null) {
      _addFriendCtrl.clear();
      _addFriendQuery = '';
    }
    setState(() {
      _addFriendNotice = match != null
          ? 'Đã gửi lời mời kết bạn tới $targetLabel (@$targetHandle)!'
          : 'Đã gửi lời mời kết bạn tới @$targetHandle (lưu phiên hiện tại).';
    });
  }

  void _openDm(String friendName) {
    setState(() => _activeDmFriend = friendName);
    final c = widget.controller;
    final target = c.spyMembers
        .where(
          (m) =>
              m.displayName.trim().toLowerCase() ==
                  friendName.trim().toLowerCase() ||
              m.username.trim().toLowerCase() ==
                  friendName.trim().toLowerCase(),
        )
        .firstOrNull;
    if (target != null && c.authSession.authenticated && c.rustReady) {
      unawaited(
        c.fetchDmMessages(target.id).then((msgs) {
          if (!mounted || msgs.isEmpty) return;
          final selfName = c.authSession.displayName.trim().toLowerCase();
          setState(() {
            _dmThreads[friendName] = [
              for (final m in msgs)
                (
                  sender: m.senderName.trim().toLowerCase() == selfName
                      ? 'Bạn'
                      : m.senderName,
                  text: m.body,
                  time: m.createdAt,
                ),
            ];
          });
        }),
      );
    }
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
    final target = widget.controller.spyMembers
        .where(
          (m) =>
              m.displayName.trim().toLowerCase() ==
                  friend.trim().toLowerCase() ||
              m.username.trim().toLowerCase() == friend.trim().toLowerCase(),
        )
        .firstOrNull;
    if (target != null &&
        widget.controller.authSession.authenticated &&
        widget.controller.rustReady) {
      unawaited(widget.controller.sendDmMessage(target.id, text));
    }
  }

  Widget _buildAddFriendTab(
    FerrumController c,
    SpyPalette p,
    List<SpyJamMember> others,
  ) {
    final q = _addFriendQuery.trim().replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    final candidates = others.where((m) {
      if (q.isEmpty) return true;
      return m.username.toLowerCase().contains(q) ||
          m.displayName.toLowerCase().contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.surfaceElevated.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kết bạn bằng tên người dùng Spytify',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tìm và gửi lời mời kết bạn tới thành viên cộng đồng Spy Jam.',
                style: TextStyle(fontSize: 11.5, color: p.textMuted),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 38,
                      child: TextField(
                        controller: _addFriendCtrl,
                        onChanged: (v) => setState(() {
                          _addFriendQuery = v;
                          _addFriendNotice = null;
                        }),
                        onSubmitted: (_) => _submitFriendRequest(c),
                        style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Nhập @username hoặc tên hiển thị...',
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: p.textMuted,
                          ),
                          prefixIcon: Icon(
                            Icons.alternate_email_rounded,
                            size: 16,
                            color: p.textMuted,
                          ),
                          filled: true,
                          fillColor: p.background.withValues(alpha: 0.65),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.accent),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 38,
                    child: FilledButton.icon(
                      onPressed: () => _submitFriendRequest(c),
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      icon: const Icon(Icons.person_add_rounded, size: 15),
                      label: const Text(
                        'Gửi lời mời',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_addFriendNotice != null) ...[
                const SizedBox(height: 8),
                Text(
                  _addFriendNotice!,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'THÀNH VIÊN SPYTIFY (${candidates.length})',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.7,
            color: p.textMuted,
          ),
        ),
        const SizedBox(height: 8),
        if (candidates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'Không tìm thấy người dùng khớp từ khóa.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
          )
        else
          for (final m in candidates) ...[
            _buildMemberFriendCard(c, p, m),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _buildMemberFriendCard(
    FerrumController c,
    SpyPalette p,
    SpyJamMember m,
  ) {
    final handle = m.username.toLowerCase();
    final isFriend = c.spyFriendUsernames.contains(handle);
    final isPending = c.spyPendingRequestUsernames.contains(handle);
    final fallback = Text(
      m.displayName.isEmpty ? '?' : m.displayName[0].toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: m.isOnline ? p.accent : p.textSecondary,
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: p.surfaceElevated.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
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
                  shape: BoxShape.circle,
                  color: p.surfaceElevated,
                  border: Border.all(color: p.border),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: _buildSpyJamAvatarImage(
                  m.avatarUrl,
                  size: 34,
                  fallback: fallback,
                ),
              ),
              if (m.isOnline)
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: switch (c.memberStatusFor(
                        m.id,
                        username: m.username,
                      )) {
                        'idle' => const Color(0xFFF59E0B),
                        'dnd' => const Color(0xFFEF4444),
                        _ => const Color(0xFF10B981),
                      },
                      shape: BoxShape.circle,
                      border: Border.all(color: p.background, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  '@${m.username}${m.isOnline ? ' · Trực tuyến' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isFriend)
            OutlinedButton.icon(
              onPressed: () => _openDm(m.displayName),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                side: BorderSide(color: p.borderStrong),
              ),
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 13),
              label: const Text('Nhắn tin', style: TextStyle(fontSize: 11)),
            )
          else if (isPending)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: () {
                    c.acceptFriendRequest(handle);
                    setState(() {});
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    side: BorderSide(color: p.accent.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    'Chấp nhận',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Hủy lời mời',
                  onPressed: () {
                    c.removeFriendOrRequest(handle);
                    setState(() {});
                  },
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size(28, 28),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(Icons.close_rounded, size: 15, color: p.textMuted),
                ),
              ],
            )
          else
            FilledButton.tonalIcon(
              onPressed: () => _submitFriendRequest(c, m.username),
              style: FilledButton.styleFrom(
                backgroundColor: p.accent.withValues(alpha: 0.14),
                foregroundColor: p.accent,
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 13),
              label: const Text(
                'Kết bạn',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final selfId = c.authSession.authenticated
        ? c.authSession.userId.trim()
        : '';
    final selfNameLower = c.authSession.authenticated
        ? c.authSession.displayName.trim().toLowerCase()
        : '';
    final others = c.spyMembers.where((m) {
      if (selfId.isNotEmpty && m.id == selfId) return false;
      if (selfNameLower.isNotEmpty &&
          (m.displayName.toLowerCase() == selfNameLower ||
              m.username.toLowerCase() == selfNameLower)) {
        return false;
      }
      return true;
    }).toList();

    final allFriends = others
        .where((m) => c.spyFriendUsernames.contains(m.username.toLowerCase()))
        .toList();
    final onlineFriends = allFriends.where((m) => m.isOnline).toList();
    final pendingMembers = <SpyJamMember>[
      for (final handle in c.spyPendingRequestUsernames)
        others.where((m) => m.username.toLowerCase() == handle).firstOrNull ??
            SpyJamMember(
              id: 'pending_$handle',
              username: handle,
              displayName: '@$handle',
              isOnline: false,
            ),
    ];

    final sq = _searchQuery.trim().toLowerCase();
    bool matchesSearch(SpyJamMember m) =>
        sq.isEmpty ||
        m.displayName.toLowerCase().contains(sq) ||
        m.username.toLowerCase().contains(sq);

    final shownList = switch (_tab) {
      'Tất cả' => allFriends.where(matchesSearch).toList(),
      'Đang theo dõi & Lời mời' => pendingMembers.where(matchesSearch).toList(),
      _ => onlineFriends.where(matchesSearch).toList(),
    };

    final sectionLabel = switch (_tab) {
      'Thêm bạn' => 'THÊM BẠN BÈ',
      'Tất cả' => 'TẤT CẢ BẠN BÈ — ${shownList.length}',
      'Đang theo dõi & Lời mời' =>
        'ĐANG THEO DÕI & LỜI MỜI — ${shownList.length}',
      _ => 'BẠN BÈ TRỰC TUYẾN — ${shownList.length}',
    };

    final filters = [
      ('Trực tuyến', Icons.circle, onlineFriends.length),
      ('Tất cả bạn bè', Icons.people_outline_rounded, allFriends.length),
      (
        'Đang theo dõi',
        Icons.person_add_alt_rounded,
        pendingMembers.length,
      ),
      ('Thêm bạn mới', Icons.person_add_alt_1_rounded, 0),
    ];
    return Row(
      children: [
        ClipRRect(
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(16)),
          child: Container(
            width: 224,
            decoration: BoxDecoration(
              color: p.isGlass
                  ? p.surface.withValues(alpha: 0.55)
                  : (p.isLight
                        ? p.surface.withValues(alpha: 0.55)
                        : const Color(0xFF080808)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
              ),
              border: Border(
                top: BorderSide(color: p.border),
                left: BorderSide(color: p.border),
                right: BorderSide(color: p.border),
              ),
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
                  child: SpyHoverImpact(
                    scale: 1.015,
                    glowColor: p.accent,
                    glowAlpha: 0.08,
                    glowBlur: 7,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      onTap: () => _selectTabIndex(i),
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
                              style: TextStyle(
                                fontSize: 10,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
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
              if (_dmThreads.isNotEmpty) ...[
                const SizedBox(height: 6),
                for (final friendName in _dmThreads.keys)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    child: InkWell(
                      onTap: () => _openDm(friendName),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: _activeDmFriend == friendName
                              ? p.surfaceElevated
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 10,
                              backgroundColor:
                                  p.accent.withValues(alpha: 0.2),
                              child: Text(
                                friendName.isEmpty
                                    ? '?'
                                    : friendName[0].toUpperCase(),
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                friendName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        ),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.isGlass
                  ? p.background
                  : (p.isLight ? p.background : const Color(0xFF0A0A0F)),
              border: Border(top: BorderSide(color: p.border)),
            ),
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
                      Icon(
                        Icons.people_alt_rounded,
                        size: 16,
                        color: p.accent,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Bạn bè',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        height: 16,
                        width: 1,
                        color: p.borderStrong,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final tab in [
                                'Trực tuyến',
                                'Tất cả',
                                'Đang theo dõi & Lời mời',
                              ]) ...[
                                SpyHoverImpact(
                                  scale: 1.02,
                                  glowColor: p.accent,
                                  glowAlpha: 0.08,
                                  glowBlur: 7,
                                  borderRadius: BorderRadius.circular(999),
                                  child: InkWell(
                                    onTap: () => _selectTabName(tab),
                                    borderRadius: BorderRadius.circular(999),
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 140,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _tab == tab
                                            ? (p.isLight
                                                  ? p.surfaceElevated
                                                  : const Color(0xFF23232E))
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        border: Border.all(
                                          color: _tab == tab
                                              ? p.borderStrong
                                              : Colors.transparent,
                                        ),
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
                                ),
                                const SizedBox(width: 6),
                              ],
                              SpyHoverImpact(
                                scale: 1.02,
                                glowColor: p.accent,
                                glowAlpha: 0.1,
                                glowBlur: 8,
                                borderRadius: BorderRadius.circular(999),
                                child: InkWell(
                                  onTap: () => _selectTabName('Thêm bạn'),
                                  borderRadius: BorderRadius.circular(999),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _tab == 'Thêm bạn'
                                          ? p.accent
                                          : p.accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: p.accent.withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: Text(
                                      'Thêm bạn',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: _tab == 'Thêm bạn'
                                            ? p.onAccent
                                            : p.accent,
                                      ),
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
                        padding: const EdgeInsets.symmetric(horizontal: 8),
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
                              child: TextField(
                                controller: _searchFriendsCtrl,
                                onChanged: (v) =>
                                    setState(() => _searchQuery = v),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  isCollapsed: true,
                                  border: InputBorder.none,
                                  hintText: 'Tìm bạn bè...',
                                  hintStyle: TextStyle(
                                    fontSize: 11.5,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                            ),
                            if (_searchQuery.isNotEmpty)
                              InkWell(
                                onTap: () {
                                  _searchFriendsCtrl.clear();
                                  setState(() => _searchQuery = '');
                                },
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 13,
                                  color: p.textMuted,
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
                                      sectionLabel,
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
                                        ? _buildAddFriendTab(c, p, others)
                                        : shownList.isEmpty
                                        ? Center(
                                            child: Padding(
                                              padding: const EdgeInsets.all(24),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 56,
                                                    height: 56,
                                                    decoration: BoxDecoration(
                                                      color: p.accent
                                                          .withValues(
                                                            alpha: 0.12,
                                                          ),
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                        color: p.accent
                                                            .withValues(
                                                              alpha: 0.35,
                                                            ),
                                                      ),
                                                    ),
                                                    alignment: Alignment.center,
                                                    child: Icon(
                                                      Icons
                                                          .people_outline_rounded,
                                                      size: 26,
                                                      color: p.accent,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 14),
                                                  Text(
                                                    _tab ==
                                                            'Đang theo dõi & Lời mời'
                                                        ? 'Chưa có lời mời kết bạn nào'
                                                        : 'Chưa có bạn bè nào trực tuyến',
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: p.textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 5),
                                                  Text(
                                                    'Kết nối với bạn bè để cùng nghe nhạc và trò chuyện trong Spy Jam.',
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: p.textMuted,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 16),
                                                  FilledButton.icon(
                                                    onPressed: () =>
                                                        _selectTabName(
                                                          'Thêm bạn',
                                                        ),
                                                    style: FilledButton.styleFrom(
                                                      backgroundColor: p.accent,
                                                      foregroundColor:
                                                          p.onAccent,
                                                      shape:
                                                          const StadiumBorder(),
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 18,
                                                            vertical: 10,
                                                          ),
                                                    ),
                                                    icon: const Icon(
                                                      Icons.person_add_rounded,
                                                      size: 16,
                                                    ),
                                                    label: const Text(
                                                      'Thêm bạn mới',
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                ],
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
                                            itemCount: shownList.length,
                                            separatorBuilder: (_, _) =>
                                                const SizedBox(height: 8),
                                            itemBuilder: (context, idx) =>
                                                _buildMemberFriendCard(
                                                  c,
                                                  p,
                                                  shownList[idx],
                                                ),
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
                        child: Builder(
                          builder: (context) {
                            final selfId = c.effectivePresenceUserId;
                            final seenActiveIds = <String>{};
                            final activeItems =
                                <
                                  ({
                                    String name,
                                    String? avatar,
                                    String status,
                                    String activity,
                                  })
                                >[];
                            for (final m in c.spyMembers) {
                              if (!m.isOnline) continue;
                              if (selfId.isNotEmpty && m.id == selfId) continue;
                              if (!seenActiveIds.add(m.id)) continue;
                              final peer = c.peerPresenceFor(
                                m.id,
                                username: m.username,
                              );
                              final activity =
                                  (peer?.listening?.isNotEmpty == true)
                                  ? '🎵 Đang nghe: ${peer!.listening}'
                                  : ((m.thought?.isNotEmpty == true)
                                        ? m.thought!
                                        : 'Đang trực tuyến trên Spytify');
                              activeItems.add((
                                name: m.displayName,
                                avatar: m.avatarUrl ?? peer?.avatarUrl,
                                status: c.memberStatusFor(
                                  m.id,
                                  username: m.username,
                                ),
                                activity: activity,
                              ));
                            }
                            for (final peer in c.onlinePeers) {
                              if (selfId.isNotEmpty && peer.id == selfId) {
                                continue;
                              }
                              if (!seenActiveIds.add(peer.id)) continue;
                              final label = peer.displayName.isNotEmpty
                                  ? peer.displayName
                                  : (peer.username.isNotEmpty
                                        ? peer.username
                                        : 'Spytify User');
                              final activity =
                                  (peer.listening?.isNotEmpty == true)
                                  ? '🎵 Đang nghe: ${peer.listening}'
                                  : ((peer.thought?.isNotEmpty == true)
                                        ? peer.thought!
                                        : 'Đang trực tuyến trên Spytify');
                              activeItems.add((
                                name: label,
                                avatar: peer.avatarUrl,
                                status: peer.status,
                                activity: activity,
                              ));
                            }

                            return Column(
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
                                if (activeItems.isEmpty)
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
                                  )
                                else
                                  Expanded(
                                    child: ListView.separated(
                                      itemCount: activeItems.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 8),
                                      itemBuilder: (_, idx) {
                                        final item = activeItems[idx];
                                        final dotColor = switch (item.status) {
                                          'idle' => const Color(0xFFF59E0B),
                                          'dnd' => const Color(0xFFEF4444),
                                          _ => const Color(0xFF10B981),
                                        };
                                        return InkWell(
                                          onTap: () => _openDm(item.name),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          child: Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(10),
                                            decoration: BoxDecoration(
                                              color: p.surface,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: p.border,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    Container(
                                                      width: 30,
                                                      height: 30,
                                                      decoration: BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color:
                                                            p.surfaceElevated,
                                                        border: Border.all(
                                                          color: p.border,
                                                        ),
                                                      ),
                                                      clipBehavior:
                                                          Clip.antiAlias,
                                                      alignment:
                                                          Alignment.center,
                                                      child:
                                                          _buildSpyJamAvatarImage(
                                                            item.avatar,
                                                            size: 30,
                                                            fallback: Text(
                                                              item.name.isEmpty
                                                                  ? '?'
                                                                  : item.name[0]
                                                                        .toUpperCase(),
                                                              style: TextStyle(
                                                                fontSize: 11,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: p.accent,
                                                              ),
                                                            ),
                                                          ),
                                                    ),
                                                    Positioned(
                                                      right: -1,
                                                      bottom: -1,
                                                      child: Container(
                                                        width: 9,
                                                        height: 9,
                                                        decoration:
                                                            BoxDecoration(
                                                              color: dotColor,
                                                              shape: BoxShape
                                                                  .circle,
                                                              border: Border.all(
                                                                color:
                                                                    p.surface,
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
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        item.name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: p.textPrimary,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 1),
                                                      Text(
                                                        item.activity,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          color:
                                                              p.textSecondary,
                                                        ),
                                                      ),
                                                    ],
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
                            );
                          },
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
    SpyJamMember? matchedMember;
    final fLower = friend.trim().toLowerCase();
    for (final m in c.spyMembers) {
      if (m.displayName.trim().toLowerCase() == fLower ||
          m.username.trim().toLowerCase() == fLower) {
        matchedMember = m;
        break;
      }
    }
    final handle = (matchedMember?.username.trim().isNotEmpty ?? false)
        ? matchedMember!.username.trim().replaceFirst('@', '')
        : friend.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final friendOnline = matchedMember != null
        ? (matchedMember.isOnline ||
              c.isUserOnline(
                matchedMember.id,
                username: matchedMember.username,
              ))
        : c.isUserOnline('', username: handle);
    final isCallingDm = c.inVoiceCall && c.voiceRoomName == 'DM · $friend';
    final opaqueMenuBg = p.isLight ? Colors.white : const Color(0xFF14161F);
    final selfName = c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Bạn';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: p.isLight ? p.surface : const Color(0xFF0E0F15),
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            children: [
              InkWell(
                onTap: () => setState(() => _activeDmFriend = null),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.arrow_back_rounded,
                        size: 14,
                        color: p.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Bạn bè',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(shape: BoxShape.circle),
                clipBehavior: Clip.antiAlias,
                child: _buildSpyJamAvatarImage(
                  matchedMember?.avatarUrl,
                  size: 34,
                  fallback: ColoredBox(
                    color: p.accent.withValues(alpha: 0.2),
                    child: Center(
                      child: Text(
                        friend.isEmpty ? '?' : friend[0].toUpperCase(),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: p.accent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            friend,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '@$handle',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: friendOnline
                                ? const Color(0xFF10B981)
                                : p.textMuted,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          friendOnline ? 'Trực tuyến' : 'Ngoại tuyến',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: friendOnline
                                ? const Color(0xFF34D399)
                                : p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!isCallingDm)
                IconButton(
                  tooltip: 'Gọi thoại',
                  onPressed: () => c.startDmPrivateCall(
                    friendName: friend,
                    member: matchedMember,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: Icon(
                    Icons.call_outlined,
                    size: 17,
                    color: p.textSecondary,
                  ),
                ),
              const SizedBox(width: 2),
              IconButton(
                tooltip: 'Thành viên',
                onPressed: () {},
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: Icon(
                  Icons.people_outline_rounded,
                  size: 17,
                  color: p.textSecondary,
                ),
              ),
              IconButton(
                tooltip: 'Tin nhắn đã ghim',
                onPressed: () => _showPinnedMessagesDialog(context, c, p),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: Icon(
                  Icons.push_pin_outlined,
                  size: 17,
                  color: p.textSecondary,
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Cài đặt đoạn chat',
                color: opaqueMenuBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: p.borderStrong),
                ),
                icon: Icon(
                  Icons.settings_outlined,
                  size: 17,
                  color: p.textSecondary,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onSelected: (value) {
                  if (value == 'clear') {
                    setState(() => _dmThreads[friend]?.clear());
                  } else if (value != '_hdr') {
                    setState(() => _autoDeleteMode = value);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    enabled: false,
                    height: 30,
                    child: Text(
                      'Cài đặt đoạn chat',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const PopupMenuDivider(height: 6),
                  PopupMenuItem(
                    enabled: false,
                    height: 24,
                    child: Text(
                      'Tự động hủy tin nhắn',
                      style: TextStyle(fontSize: 10.5, color: p.textMuted),
                    ),
                  ),
                  for (final opt in const [
                    'Tắt (Giữ vĩnh viễn)',
                    'Tự hủy tức thì (30 giây)',
                    'Tự hủy sau 6 tiếng',
                    'Tự hủy sau 12 tiếng',
                    'Tự hủy sau 24 tiếng (1 ngày)',
                  ])
                    PopupMenuItem(
                      value: opt,
                      height: 34,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              opt,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _autoDeleteMode == opt
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: p.textPrimary,
                              ),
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
                  const PopupMenuDivider(height: 8),
                  PopupMenuItem(
                    value: 'clear',
                    height: 36,
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 15,
                          color: p.danger,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Xóa toàn bộ tin nhắn',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (isCallingDm)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            decoration: BoxDecoration(
              color: p.isLight ? p.surfaceElevated : const Color(0xFF0A0B10),
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Column(
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF10B981),
                              width: 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFF10B981,
                                ).withValues(alpha: 0.28),
                                blurRadius: 14,
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: _buildSpyJamAvatarImage(
                              c.profileAvatarPath,
                              size: 66,
                              fallback: ColoredBox(
                                color: p.accent.withValues(alpha: 0.2),
                                child: Center(
                                  child: Text(
                                    selfName.substring(0, 1).toUpperCase(),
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
                        if (_dmCameraOn) ...[
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: p.accent.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Text(
                              'CAM',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: p.accent,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          selfName,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 28),
                    Column(
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFFF59E0B),
                              width: 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFFF59E0B,
                                ).withValues(alpha: 0.28),
                                blurRadius: 14,
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: _buildSpyJamAvatarImage(
                              matchedMember?.avatarUrl,
                              size: 66,
                              fallback: ColoredBox(
                                color: const Color(
                                  0xFFF59E0B,
                                ).withValues(alpha: 0.2),
                                child: Center(
                                  child: Text(
                                    friend.isEmpty
                                        ? '?'
                                        : friend[0].toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFFBBF24),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          friend,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.isLight
                            ? p.surface
                            : const Color(0xFF151722),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: c.micMuted ? 'Bật mic' : 'Tắt mic',
                            onPressed: c.toggleMicMute,
                            icon: Icon(
                              c.micMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_none_rounded,
                              size: 17,
                              color: c.micMuted ? p.danger : p.textPrimary,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Tai nghe',
                            onPressed: c.toggleRadioBotMute,
                            icon: Icon(
                              c.radioBotMuted
                                  ? Icons.headset_off_rounded
                                  : Icons.headphones_outlined,
                              size: 17,
                              color: c.radioBotMuted
                                  ? p.danger
                                  : p.textPrimary,
                            ),
                          ),
                          IconButton(
                            tooltip: _dmCameraOn ? 'Tắt Camera' : 'Bật Camera',
                            onPressed: () =>
                                setState(() => _dmCameraOn = !_dmCameraOn),
                            icon: Icon(
                              _dmCameraOn
                                  ? Icons.videocam_rounded
                                  : Icons.videocam_off_outlined,
                              size: 17,
                              color: _dmCameraOn ? p.accent : p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.isLight
                            ? p.surface
                            : const Color(0xFF151722),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Chia sẻ màn hình',
                            onPressed: () =>
                                showScreenSharePickerDialog(context, c, p),
                            icon: Icon(
                              Icons.desktop_windows_outlined,
                              size: 17,
                              color: p.textPrimary,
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
                        ],
                      ),
                    ),
                    Tooltip(
                      message: 'Kết thúc gọi',
                      child: Material(
                        color: p.danger,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => c.toggleVoiceCall(),
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(
                              Icons.call_end_rounded,
                              size: 19,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: p.isLight
                                ? p.surfaceElevated
                                : const Color(0xFF171923),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 21,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Bắt đầu cuộc trò chuyện với $friend!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Gửi lời chào hoặc chia sẻ bài hát bạn đang nghe cho @$handle.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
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
                        Builder(
                          builder: (ctx) {
                            final dmImg = _extractChatImageUrl(m.text);
                            if (dmImg == null) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 320,
                                  maxHeight: 200,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.network(
                                    dmImg,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (c.dmCallHistoryFor(friend).isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final log in c.dmCallHistoryFor(friend).reversed.take(3))
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            log.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          log.time,
                          style: TextStyle(fontSize: 10, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: p.isLight ? p.surface : const Color(0xFF0D0D12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
              Builder(
                builder: (btnCtx) => IconButton(
                  tooltip: 'Đính kèm',
                  onPressed: () async {
                    final choice = await showSpyAnchoredPopover<String>(
                      anchorContext: btnCtx,
                      palette: p,
                      openUpward: true,
                      minWidth: 210,
                      items: const [
                        SpyPopoverItem<String>(
                          value: 'Tải Lên Tệp',
                          label: 'Tải Lên Tệp',
                          icon: Icons.upload_file_rounded,
                        ),
                        SpyPopoverItem<String>(
                          value: 'Gửi Ảnh',
                          label: 'Gửi Ảnh',
                          icon: Icons.image_outlined,
                        ),
                        SpyPopoverItem<String>(
                          value: 'Chia sẻ Album',
                          label: 'Chia sẻ Album',
                          icon: Icons.album_outlined,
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
                        _sendDm();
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
                child: Focus(
                  onKeyEvent: (node, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.keyV &&
                        HardwareKeyboard.instance.isControlPressed) {
                      unawaited(
                        _tryPasteClipboardImage(
                          context,
                          c,
                          scope: 'dm',
                          onUploaded: (url) {
                            _dmCtrl.text = '🖼️ $url';
                            _sendDm();
                          },
                        ),
                      );
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    controller: _dmCtrl,
                    onSubmitted: (_) => _sendDm(),
                    style: TextStyle(fontSize: 13, color: p.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Nhắn @$handle',
                      hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Gửi tin nhắn',
                onPressed: _sendDm,
                iconSize: 18,
                color: p.accent,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
        ),
      ],
    );
  }
}
