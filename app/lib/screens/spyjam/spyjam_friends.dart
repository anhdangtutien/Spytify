part of '../spyjam_screen.dart';

class _DmLine {
  _DmLine({required this.text, required this.mine, required this.sentAt});

  final String text;
  final bool mine;
  final DateTime? sentAt;

  /// Tin chưa lên được máy chủ.
  bool failed = false;
  bool sending = false;
}

/// Các đoạn chat riêng đang có và đoạn đang mở.
class _DirectMessages extends ChangeNotifier {
  _DirectMessages(this.controller) {
    controller.addListener(_onController);
  }

  final FerrumController controller;
  final Map<String, List<_DmLine>> threads = {};
  final Set<String> _loadedFriends = {};
  String? activeFriend;

  /// Giờ tự hủy của đoạn đang mở: 0 là tắt, -1 là 30 giây.
  int autoDeleteHours = 0;
  Timer? _timer;
  bool _refreshing = false;
  bool _refreshAgain = false;

  bool isLoading(String friend) =>
      _online &&
      activeFriend == friend &&
      _refreshing &&
      !_loadedFriends.contains(friend) &&
      (threads[friend]?.isEmpty ?? true);

  /// Tăng khi một tin bắt đầu gửi và khi gửi xong, để bỏ lượt tải chồng lên nó.
  int _sendVersion = 0;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    controller.removeListener(_onController);
    super.dispose();
  }

  bool get _online =>
      controller.authSession.authenticated && controller.rustReady;

  SpyJamMember? memberFor(String friend) {
    final clean = friend.trim().toLowerCase();
    final pool = controller.spyAllMembers.isNotEmpty
        ? controller.spyAllMembers
        : controller.spyMembers;
    return pool
        .where(
          (m) =>
              m.displayName.trim().toLowerCase() == clean ||
              m.username.trim().toLowerCase() == clean,
        )
        .firstOrNull;
  }

  bool unreadFrom(SpyJamMember? member) =>
      member != null && controller.unreadDmUserIds.contains(member.id);

  void _onController() {
    final friend = activeFriend;
    if (friend == null) return;
    final target = memberFor(friend);
    if (target != null && controller.unreadDmUserIds.remove(target.id)) {
      unawaited(refresh());
    }
  }

  void open(String friend) {
    activeFriend = friend;
    autoDeleteHours = 0;
    _timer?.cancel();
    final target = memberFor(friend);
    if (target != null && (threads[friend]?.isEmpty ?? true)) {
      final cached = controller.dmMessagesCacheByUserId[target.id];
      if (cached != null) {
        threads[friend] = [
          for (final m in cached)
            _DmLine(
              text: m.body,
              mine: m.senderId == controller.authSession.userId,
              sentAt: DateTime.tryParse(m.createdAt)?.toLocal(),
            ),
        ];
        _loadedFriends.add(friend);
      }
    }
    notifyListeners();
    if (target == null || !_online) return;
    controller.unreadDmUserIds.remove(target.id);
    // Phòng khi thông báo tin mới bị lỡ, và để dọn tin hết hạn.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => refresh());
    unawaited(refresh());
    unawaited(
      controller.fetchDmAutoDelete(target.id).then((hours) {
        if (_disposed || hours == null || activeFriend != friend) return;
        autoDeleteHours = hours;
        notifyListeners();
        if (hours != 0) unawaited(refresh());
      }),
    );
  }

  /// Tải lại đoạn đang mở và bỏ những tin đã hết hạn.
  Future<void> refresh() async {
    final friend = activeFriend;
    final target = friend == null ? null : memberFor(friend);
    if (friend == null || target == null || !_online) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    notifyListeners();
    try {
      final version = _sendVersion;
      final messages = await controller.fetchDmMessages(target.id);
      if (_disposed || messages == null) return;
      if (version != _sendVersion) {
        // Tin vừa gửi chưa có trong lượt này; tải lại khi gửi xong.
        _refreshAgain = !(threads[friend]?.any((l) => l.sending) ?? false);
        return;
      }
      final cutoff = activeFriend == friend ? _cutoff : null;
      var expired = false;
      final lines = <_DmLine>[];
      for (final m in messages) {
        final sentAt = DateTime.tryParse(m.createdAt)?.toLocal();
        if (cutoff != null && sentAt != null && sentAt.isBefore(cutoff)) {
          expired = true;
          continue;
        }
        lines.add(
          _DmLine(
            text: m.body,
            mine: m.senderId == controller.authSession.userId,
            sentAt: sentAt,
          ),
        );
      }
      threads[friend] = [
        ...lines,
        ...?threads[friend]?.where((l) => l.sending || l.failed),
      ];
      _loadedFriends.add(friend);
      notifyListeners();
      if (expired) {
        unawaited(controller.purgeDmMessages(target.id, cutoff!));
      }
    } finally {
      _refreshing = false;
      if (!_disposed) notifyListeners();
      if (_refreshAgain && !_disposed) {
        _refreshAgain = false;
        unawaited(refresh());
      }
    }
  }

  DateTime? get _cutoff => switch (autoDeleteHours) {
    0 => null,
    -1 => DateTime.now().subtract(const Duration(seconds: 30)),
    final hours => DateTime.now().subtract(Duration(hours: hours)),
  };

  void close() {
    if (activeFriend == null) return;
    activeFriend = null;
    _timer?.cancel();
    notifyListeners();
  }

  Future<bool> setAutoDelete(int hours) async {
    final target = memberFor(activeFriend ?? '');
    if (target == null || !_online) return false;
    final before = autoDeleteHours;
    autoDeleteHours = hours;
    notifyListeners();
    final ok = await controller.setDmAutoDelete(target.id, hours);
    if (_disposed) return ok;
    if (ok) {
      unawaited(refresh());
    } else {
      autoDeleteHours = before;
      notifyListeners();
    }
    return ok;
  }

  Future<bool> clear(String friend) async {
    final target = memberFor(friend);
    final ok =
        target == null ||
        !_online ||
        await controller.clearDmMessages(target.id);
    if (_disposed || !ok) return ok;
    threads[friend]?.clear();
    notifyListeners();
    return ok;
  }

  Future<void> send(String friend, String text) =>
      _deliver(friend, _DmLine(text: text, mine: true, sentAt: DateTime.now()));

  Future<void> retry(String friend, _DmLine line) {
    threads[friend]?.remove(line);
    return send(friend, line.text);
  }

  Future<void> _deliver(String friend, _DmLine line) async {
    line.sending = true;
    _sendVersion++;
    threads.putIfAbsent(friend, () => []).add(line);
    controller.recordDmContactSent(friend);
    notifyListeners();
    final target = memberFor(friend);
    final ok =
        target != null &&
        _online &&
        await controller.sendDmMessage(target.id, line.text);
    if (_disposed) return;
    line.sending = false;
    line.failed = !ok;
    _sendVersion++;
    notifyListeners();
    if (ok) unawaited(refresh());
  }
}

/// Danh sách tin nhắn riêng trong bảng bên trái.
class _DmList extends StatelessWidget {
  const _DmList({
    required this.controller,
    required this.palette,
    required this.messages,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final _DirectMessages messages;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    controller.ensureDmContactsLoaded();
    final seen = <String>{};
    final names = <String>[];
    void addName(String? raw) {
      final clean = raw?.trim() ?? '';
      if (clean.isEmpty) return;
      if (seen.add(clean.toLowerCase())) {
        names.add(clean);
      }
    }

    // 1. Người đã nhắn tin (kể cả chưa kết bạn), mới nhắn nhất ở đầu.
    for (final name in controller.dmRecentContacts) {
      addName(name);
    }
    // 2. Bạn bè còn lại giữ nguyên thứ tự, không nhảy lên đầu khi chỉ xem.
    final friendPool = controller.spyAllMembers.isNotEmpty
        ? controller.spyAllMembers
        : controller.spyMembers;
    for (final m in friendPool) {
      if (controller.spyFriendUsernames.contains(m.username.toLowerCase())) {
        addName(m.displayName);
      }
    }
    // 3. Đoạn chat đang mở (nếu chưa có trong danh sách) đặt ở cuối, không đẩy lên đầu.
    addName(messages.activeFriend);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Text(tr('Tin nhắn', 'Messages'), style: spyDisplayStyle(p, size: 24)),
        const SizedBox(height: 8),
        if (names.isEmpty)
          Text(
            tr(
              'Kết bạn để bắt đầu nhắn tin.',
              'Add a friend to start messaging.',
            ),
            style: TextStyle(fontSize: 15, color: p.textSecondary),
          ),
        for (final name in names) _buildRow(p, name),
      ],
    );
  }

  Widget _buildRow(SpyPalette p, String name) {
    final member = messages.memberFor(name);
    final online = member?.isOnline ?? false;
    final selected = messages.activeFriend == name;
    return Material(
      color: selected ? p.surfaceElevated : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => messages.open(name),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              _SpyAvatar(
                palette: p,
                name: name,
                url: member?.avatarUrl,
                size: 40,
                dimmed: !online,
                status: online
                    ? controller.memberStatusFor(
                        member!.id,
                        username: member.username,
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: online ? p.textPrimary : p.textSecondary,
                  ),
                ),
              ),
              if (messages.unreadFrom(member))
                Semantics(
                  label: tr('Có tin mới', 'New message'),
                  child: Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: p.accent,
                      shape: BoxShape.circle,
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

enum _FriendTab { online, all, requests, community }

/// Trang bạn bè: ai đang nghe gì, danh sách bạn và đoạn chat đang mở.
class _FriendsView extends StatefulWidget {
  const _FriendsView({
    required this.controller,
    required this.palette,
    required this.messages,
    required this.onOpenServer,
    this.compact = false,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final _DirectMessages messages;
  final ValueChanged<String> onOpenServer;
  final bool compact;

  @override
  State<_FriendsView> createState() => _FriendsViewState();
}

class _FriendsViewState extends State<_FriendsView> {
  _FriendTab _tab = _FriendTab.online;
  final TextEditingController _addFriendCtrl = TextEditingController();
  String _addFriendQuery = '';
  String? _addFriendNotice;
  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _syncTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      final c = widget.controller;
      if (!mounted ||
          !c.rustReady ||
          !c.authSession.authenticated ||
          c.section != NavSection.spyjam ||
          !c.spyJamShowFriends) {
        return;
      }
      unawaited(c.loadCloudFollowGraph());
      if (_tab == _FriendTab.community) {
        unawaited(c.loadCommunities());
      } else if (_tab == _FriendTab.requests) {
        unawaited(c.loadJoinRequests());
      }
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _addFriendCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final c = widget.controller;
    unawaited(c.loadCommunities());
    unawaited(c.loadJoinRequests());
    // Lời mời được ghép với danh sách thành viên nên cần có thành viên trước.
    if (c.spyMembers.isEmpty) await c.loadSpyJamMembers();
    await c.loadCloudFollowGraph();
  }

  /// Chạy một thao tác cần mạng, báo [failure] khi không được.
  Future<void> _try(Future<bool> action, String failure) async {
    final ok = await action;
    if (mounted) setState(() => _addFriendNotice = ok ? null : failure);
  }

  Future<void> _submitFriendRequest(
    FerrumController c, [
    String? explicitUsername,
  ]) async {
    final raw = (explicitUsername ?? _addFriendCtrl.text).trim();
    final clean = raw.replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    if (clean.isEmpty) {
      setState(
        () => _addFriendNotice = tr(
          'Nhập @tên của người bạn muốn kết bạn.',
          'Enter the @name of the person you want to add.',
        ),
      );
      return;
    }
    final selfUser = c.authSession.authenticated
        ? c.authSession.displayName.trim().toLowerCase()
        : '';
    if (selfUser.isNotEmpty && clean == selfUser) {
      setState(
        () => _addFriendNotice = tr(
          'Bạn không thể tự gửi lời mời cho chính mình.',
          "You can't send a request to yourself.",
        ),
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
        () => _addFriendNotice = tr(
          '$targetLabel đã có trong danh sách bạn bè.',
          '$targetLabel is already your friend.',
        ),
      );
      return;
    }
    if (c.spySentRequestUsernames.contains(targetHandle)) {
      setState(
        () => _addFriendNotice = tr(
          'Đã gửi lời mời đến $targetLabel trước đó.',
          'You already sent a request to $targetLabel.',
        ),
      );
      return;
    }
    if (match == null && c.rustReady) {
      setState(
        () => _addFriendNotice = tr(
          'Không tìm thấy ai tên @$targetHandle.',
          'No one named @$targetHandle.',
        ),
      );
      return;
    }
    final invitedMe = c.spyPendingRequestUsernames.contains(targetHandle);
    if (explicitUsername == null) {
      _addFriendCtrl.clear();
      _addFriendQuery = '';
    }
    final ok = await c.sendFriendRequest(targetHandle);
    if (!mounted) return;
    setState(() {
      _addFriendNotice = !ok
          ? tr(
              'Chưa gửi được lời mời tới $targetLabel. Kiểm tra mạng rồi thử lại.',
              "Couldn't send the request to $targetLabel. Check your connection and try again.",
            )
          : invitedMe
          ? tr(
              'Bạn và $targetLabel đã là bạn bè.',
              'You and $targetLabel are already friends.',
            )
          : tr(
              'Đã gửi lời mời kết bạn tới $targetLabel.',
              'Friend request sent to $targetLabel.',
            );
    });
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.messages.activeFriend;
    if (active != null) {
      final chat = _DmConversation(
        key: ValueKey('dm-$active'),
        controller: widget.controller,
        palette: widget.palette,
        messages: widget.messages,
        friend: active,
        compact: widget.compact,
      );
      return widget.compact
          ? chat
          : Padding(padding: const EdgeInsets.only(left: 12), child: chat);
    }
    return _buildMain(context);
  }

  Widget _buildMain(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final selfId = c.authSession.authenticated
        ? c.authSession.userId.trim()
        : '';
    final selfName = c.authSession.authenticated
        ? c.authSession.displayName.trim().toLowerCase()
        : '';
    final memberPool = c.spyAllMembers.isNotEmpty
        ? c.spyAllMembers
        : c.spyMembers;
    final others = [
      for (final m in memberPool)
        if (!(selfId.isNotEmpty && m.id == selfId) &&
            !(selfName.isNotEmpty &&
                (m.displayName.toLowerCase() == selfName ||
                    m.username.toLowerCase() == selfName)))
          m,
    ];
    final friends = [
      for (final m in others)
        if (c.spyFriendUsernames.contains(m.username.toLowerCase())) m,
    ];
    final online = [
      for (final m in friends)
        if (m.isOnline) m,
    ];
    List<SpyJamMember> resolve(Iterable<String> handles) => [
      for (final handle in handles)
        others.where((m) => m.username.toLowerCase() == handle).firstOrNull ??
            SpyJamMember(
              id: 'pending_$handle',
              username: handle,
              displayName: '@$handle',
            ),
    ];
    final received = resolve(c.spyPendingRequestUsernames);
    final sent = resolve(c.spySentRequestUsernames);
    final requestCount = received.length;
    // Không gợi ý danh sách người lạ khi gõ username để bảo mật;
    // người dùng nhập đúng @username rồi bấm Kết bạn.
    const searching = false;
    final shown = switch (_tab) {
      _FriendTab.online => online,
      _FriendTab.all => friends,
      _FriendTab.requests || _FriendTab.community => const <SpyJamMember>[],
    };
    final emptyText = _tab == _FriendTab.online
        ? tr('Chưa có bạn bè nào trực tuyến.', 'No friends online.')
        : tr(
            'Bạn chưa có bạn bè nào. Nhập @tên ở trên để kết bạn.',
            'You have no friends here yet. Enter an @name above to add one.',
          );
    final listening = c.listeningFriends;
    final side = widget.compact ? 16.0 : 20.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        side,
        widget.compact ? 4 : 0,
        side,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: _buildAddField(c, p),
          ),
        ),
        if (_addFriendNotice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _addFriendNotice!,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
          ),
        if (!searching) ...[
          const SizedBox(height: 20),
          Text(
            tr('Bạn bè đang nghe', 'Friends listening now'),
            style: spyDisplayStyle(p, size: widget.compact ? 28 : 38),
          ),
          const SizedBox(height: 12),
          if (listening.isEmpty)
            Text(
              tr(
                'Chưa có ai mở nhạc. Khi bạn bè nghe bài nào, bài đó hiện ở đây.',
                'No one is playing music. When a friend plays a song, it shows here.',
              ),
              style: TextStyle(
                fontSize: 16,
                height: 1.45,
                color: p.textSecondary,
              ),
            )
          else
            SizedBox(
              height: widget.compact ? 152 : 190,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: listening.length,
                separatorBuilder: (_, _) =>
                    SizedBox(width: widget.compact ? 14 : 24),
                itemBuilder: (context, idx) => _ListeningCover(
                  palette: p,
                  peer: listening[idx],
                  size: widget.compact ? 92 : 128,
                  selected:
                      widget.messages.activeFriend == _peerName(listening[idx]),
                  onTap: () => widget.messages.open(_peerName(listening[idx])),
                ),
              ),
            ),
          const SizedBox(height: 16),
          Builder(
            builder: (context) {
              final tabs = [
                (
                  _FriendTab.online,
                  tr('Trực tuyến ${online.length}', 'Online ${online.length}'),
                ),
                (
                  _FriendTab.all,
                  tr('Tất cả ${friends.length}', 'All ${friends.length}'),
                ),
                (
                  _FriendTab.requests,
                  tr('Lời mời $requestCount', 'Requests $requestCount'),
                ),
                (_FriendTab.community, tr('Cộng đồng', 'Community')),
              ];
              void selectTab(_FriendTab tab) {
                setState(() => _tab = tab);
                if (tab == _FriendTab.community) {
                  unawaited(c.loadCommunities());
                } else if (tab == _FriendTab.requests) {
                  unawaited(c.loadCloudFollowGraph());
                  unawaited(c.loadJoinRequests());
                } else {
                  unawaited(c.loadCloudFollowGraph());
                }
              }

              if (widget.compact) {
                final barContent = Padding(
                  padding: const EdgeInsets.all(3),
                  child: Row(
                    children: [
                      for (final (tab, label) in tabs)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: _tab == tab,
                            child: Material(
                              color: _tab == tab
                                  ? p.textPrimary
                                  : Colors.transparent,
                              shape: const StadiumBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => selectTab(tab),
                                child: SizedBox(
                                  height: 36,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          label,
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: _tab == tab
                                                ? p.canvas
                                                : p.textPrimary,
                                          ),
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
                );
                return p.isLiquidGlass
                    ? SpyGlassPill(palette: p, radius: 22, child: barContent)
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: barContent,
                      );
              }

              final row = Padding(
                padding: const EdgeInsets.all(3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (tab, label) in tabs)
                      SpyChoicePill(
                        palette: p,
                        label: label,
                        selected: _tab == tab,
                        onTap: () => selectTab(tab),
                      ),
                  ],
                ),
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: p.isLiquidGlass
                    ? SpyGlassPill(palette: p, radius: 26, child: row)
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: row,
                      ),
              );
            },
          ),
        ],
        const SizedBox(height: 12),
        if (!searching && _tab == _FriendTab.requests)
          ..._buildRequests(c, p, received, sent)
        else if (!searching && _tab == _FriendTab.community)
          ..._buildCommunities(c, p)
        else if (shown.isEmpty)
          _note(p, emptyText)
        else
          for (final m in shown) _buildRow(c, p, m),
      ],
    );
  }

  Widget _note(SpyPalette p, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      text,
      style: TextStyle(fontSize: 16, height: 1.45, color: p.textSecondary),
    ),
  );

  Widget _sectionTitle(SpyPalette p, String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 4),
    child: Text(text, style: spyDisplayStyle(p, size: 20)),
  );

  List<Widget> _buildRequests(
    FerrumController c,
    SpyPalette p,
    List<SpyJamMember> received,
    List<SpyJamMember> sent,
  ) => [
    if (received.isEmpty && sent.isEmpty)
      _note(p, tr('Chưa có lời mời kết bạn nào.', 'No friend requests yet.')),
    if (received.isNotEmpty) ...[
      _sectionTitle(p, tr('Lời mời nhận được', 'Received')),
      for (final m in received) _buildRow(c, p, m),
    ],
    if (sent.isNotEmpty) ...[
      _sectionTitle(p, tr('Đã gửi', 'Sent')),
      for (final m in sent) _buildRow(c, p, m),
    ],
  ];

  Widget _twoLines(SpyPalette p, String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
      Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14, color: p.textSecondary),
      ),
    ],
  );

  List<Widget> _buildCommunities(FerrumController c, SpyPalette p) {
    if (c.communities.isNotEmpty) {
      return [for (final item in c.communities) _buildCommunity(c, p, item)];
    }
    if (c.communitiesLoading) {
      return [_note(p, tr('Đang tải cộng đồng...', 'Loading communities...'))];
    }
    if (!c.communitiesFailed) {
      return [
        _note(
          p,
          c.authSession.authenticated
              ? tr(
                  'Chưa có cộng đồng nào. Tạo máy chủ rồi bật "Hiện trong Cộng đồng" để mọi người xin vào.',
                  'No communities yet. Create a server and turn on "Show in Community" so people can ask to join.',
                )
              : tr(
                  'Đăng nhập để xem và xin vào các cộng đồng.',
                  'Sign in to see communities and ask to join.',
                ),
        ),
      ];
    }
    return [
      _note(
        p,
        tr('Chưa tải được danh sách cộng đồng.', "Couldn't load communities."),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: SpyPillButton(
          palette: p,
          label: tr('Thử lại', 'Try again'),
          onTap: () => unawaited(c.loadCommunities()),
        ),
      ),
    ];
  }

  Widget _buildCommunity(
    FerrumController c,
    SpyPalette p,
    SpyJamCommunity item,
  ) {
    final joined = item.joined || c.spyServers.any((s) => s.id == item.id);
    final (label, action) = joined
        ? (tr('Mở', 'Open'), () => widget.onOpenServer(item.id))
        : item.requested
        ? (
            tr('Hủy yêu cầu', 'Cancel request'),
            () => unawaited(
              _try(
                c.cancelJoinRequest(item.id),
                tr(
                  'Chưa hủy được yêu cầu. Kiểm tra mạng rồi thử lại.',
                  "Couldn't cancel the request. Check your connection and try again.",
                ),
              ),
            ),
          )
        : item.full
        ? (tr('Đã đầy', 'Full'), null)
        : (
            tr('Xin vào', 'Ask to join'),
            () => unawaited(
              _try(
                c.requestJoinCommunity(item.id),
                tr(
                  'Chưa gửi được yêu cầu vào ${item.name}. Kiểm tra mạng rồi thử lại.',
                  "Couldn't send the request to ${item.name}. Check your connection and try again.",
                ),
              ),
            ),
          );
    String resolvedIcon = item.icon.trim();
    bool isImg(String v) =>
        v.startsWith('http://') ||
        v.startsWith('https://') ||
        v.startsWith('data:image/');
    if (!isImg(resolvedIcon)) {
      final localSrv = c.spyServers.where((s) => s.id == item.id).firstOrNull;
      final srvUrl = localSrv?.iconUrl?.trim() ?? '';
      if (isImg(srvUrl)) {
        resolvedIcon = srvUrl;
      } else if (item.official) {
        final officialUrl = c.officialServerAvatarUrl?.trim() ?? '';
        if (isImg(officialUrl)) resolvedIcon = officialUrl;
      }
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          SpyServerIcon(
            palette: p,
            name: item.name,
            icon: resolvedIcon,
            official: item.official,
            size: 56,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: _twoLines(
              p,
              item.name,
              [
                if (item.requested && !joined)
                  tr('Đang chờ duyệt', 'Waiting for approval'),
                tr(
                  '${item.memberCount} thành viên',
                  '${item.memberCount} members',
                ),
                if (item.description.isNotEmpty) item.description,
              ].join(', '),
            ),
          ),
          const SizedBox(width: 10),
          SpyPillButton(palette: p, label: label, height: 44, onTap: action),
        ],
      ),
    );
  }

  Widget _buildAddField(FerrumController c, SpyPalette p) {
    return _GlassField(
      controller: c,
      palette: p,
      height: 56,
      child: Row(
        children: [
          const SizedBox(width: 18),
          Expanded(
            child: TextField(
              controller: _addFriendCtrl,
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              onChanged: (v) => setState(() {
                _addFriendQuery = v;
                _addFriendNotice = null;
              }),
              onSubmitted: (_) => _submitFriendRequest(c),
              style: TextStyle(fontSize: 16, color: p.textPrimary),
              decoration: _bareInput(
                p,
                widget.compact
                    ? tr('Thêm bạn @tên', 'Add by @name')
                    : tr(
                        'Tìm hoặc thêm bạn bằng @tên',
                        'Find or add a friend by @name',
                      ),
              ),
            ),
          ),
          if (_addFriendQuery.isNotEmpty)
            _RoundButton(
              palette: p,
              icon: Icons.close_rounded,
              tooltip: tr('Xóa', 'Delete'),
              onTap: () => setState(() {
                _addFriendCtrl.clear();
                _addFriendQuery = '';
              }),
              filled: false,
            ),
          const SizedBox(width: 6),
          FilledButton(
            onPressed: () => _submitFriendRequest(c),
            style: FilledButton.styleFrom(
              backgroundColor: p.textPrimary,
              foregroundColor: p.canvas,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: const StadiumBorder(),
            ),
            child: Text(
              tr('Kết bạn', 'Add friend'),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 1),
        ],
      ),
    );
  }

  Widget _buildRow(FerrumController c, SpyPalette p, SpyJamMember m) {
    final handle = m.username.toLowerCase();
    final isFriend = c.spyFriendUsernames.contains(handle);
    final invitedMe = c.spyPendingRequestUsernames.contains(handle);
    final sent = c.spySentRequestUsernames.contains(handle);
    final listening = c
        .peerPresenceFor(m.id, username: m.username)
        ?.listening
        ?.trim();
    final thought = m.thought?.trim() ?? '';
    final subtitle = (listening != null && listening.isNotEmpty)
        ? tr('Đang nghe $listening', 'Listening to $listening')
        : thought.isNotEmpty
        ? thought
        : (m.isOnline
              ? tr('Trực tuyến', 'Online')
              : tr('Ngoại tuyến', 'Offline'));
    final selected = widget.messages.activeFriend == m.displayName;
    return Material(
      color: selected ? p.surfaceElevated : Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isFriend ? () => widget.messages.open(m.displayName) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              _SpyAvatar(
                palette: p,
                name: m.displayName,
                url: m.avatarUrl,
                dimmed: !m.isOnline,
                status: m.isOnline
                    ? c.memberStatusFor(m.id, username: m.username)
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(child: _twoLines(p, m.displayName, subtitle)),
              const SizedBox(width: 10),
              if (isFriend) ...[
                if (!widget.compact)
                  Text(
                    '@${m.username}',
                    style: TextStyle(fontSize: 14, color: p.textMuted),
                  ),
              ] else if (invitedMe) ...[
                SpyPillButton(
                  palette: p,
                  label: tr('Chấp nhận', 'Accept'),
                  height: 44,
                  onTap: () => unawaited(
                    _try(
                      c.acceptFriendRequest(handle),
                      tr(
                        'Chưa chấp nhận được lời mời. Kiểm tra mạng rồi thử lại.',
                        "Couldn't accept the request. Check your connection and try again.",
                      ),
                    ),
                  ),
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.close_rounded,
                  tooltip: tr('Từ chối', 'Decline'),
                  onTap: () => unawaited(c.removeFriendOrRequest(handle)),
                  filled: false,
                ),
              ] else if (sent) ...[
                SpyPillButton(
                  palette: p,
                  label: tr('Thu hồi', 'Take back'),
                  height: 44,
                  onTap: () => unawaited(c.removeFriendOrRequest(handle)),
                ),
              ] else
                SpyPillButton(
                  palette: p,
                  label: tr('Kết bạn', 'Add friend'),
                  height: 44,
                  onTap: () => _submitFriendRequest(c, m.username),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _peerName(PeerPresenceState peer) =>
    peer.displayName.trim().isEmpty ? peer.username : peer.displayName.trim();

/// Bìa bài một người đang nghe, kèm ảnh đại diện ở góc.
class _ListeningCover extends StatelessWidget {
  const _ListeningCover({
    required this.palette,
    required this.peer,
    required this.size,
    required this.selected,
    required this.onTap,
  });

  final SpyPalette palette;
  final PeerPresenceState peer;
  final double size;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final name = _peerName(peer);
    final song = peer.listening?.split(' — ').first.trim() ?? '';
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(size / 2),
        child: SizedBox(
          width: size + 8,
          child: Column(
            children: [
              SizedBox.square(
                dimension: size,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            width: 3,
                            color: selected ? p.accent : p.borderStrong,
                          ),
                        ),
                        child: SpyArt(
                          palette: p,
                          url: peer.listeningCover,
                          label: song,
                          radius: size / 2,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: _SpyAvatar(
                        palette: p,
                        name: name,
                        url: peer.avatarUrl,
                        size: size * 0.3,
                        ringColor: p.canvas,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              Text(
                song,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.3,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bài người bạn đang nghe, nằm trên đầu đoạn chat riêng.
class _NowPlayingCard extends StatelessWidget {
  const _NowPlayingCard({
    required this.palette,
    required this.listening,
    required this.cover,
    required this.onListen,
  });

  final SpyPalette palette;

  /// Dạng "Tên bài — Nghệ sĩ".
  final String listening;
  final String? cover;
  final VoidCallback onListen;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final parts = listening.split(' — ');
    final song = parts.first.trim();
    final artist = parts.skip(1).join(' — ').trim();
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(34),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 50,
            child: SpyArt(palette: p, url: cover, label: song, radius: 25),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  artist.isEmpty ? tr('Đang nghe', 'Listening now') : artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Tooltip(
            message: tr('Phát bài $listening', 'Play $listening'),
            child: SpyPillButton(
              palette: p,
              label: tr('Nghe cùng', 'Listen along'),
              icon: Icons.graphic_eq_rounded,
              primary: true,
              onTap: onListen,
            ),
          ),
        ],
      ),
    );
  }
}

/// Đoạn chat riêng với một người bạn.
class _DmConversation extends StatefulWidget {
  const _DmConversation({
    super.key,
    required this.controller,
    required this.palette,
    required this.messages,
    required this.friend,
    this.compact = false,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final _DirectMessages messages;
  final String friend;
  final bool compact;

  @override
  State<_DmConversation> createState() => _DmConversationState();
}

class _DmConversationState extends State<_DmConversation> {
  final VesperTextController _input = VesperTextController();
  bool _iconPickerOpen = false;

  _DirectMessages get _dm => widget.messages;

  @override
  void dispose() {
    _input.dispose();
    _image.dispose();
    super.dispose();
  }

  final _PendingImage _image = _PendingImage();

  /// Gửi chữ cùng ảnh đang chờ, nếu có.
  Future<void> _send() async {
    if (_iconPickerOpen) setState(() => _iconPickerOpen = false);
    var text = _input.wireText.trim();
    if (_image.value != null) {
      if (_image.sending) return;
      final friend = widget.friend;
      final url = await _image.upload(widget.controller, scope: 'dm');
      if (url == null || !mounted || friend != widget.friend) return;
      _image.clear();
      text = [_input.wireText.trim(), '🖼️ $url']
          .where((part) => part.isNotEmpty)
          .join('\n');
    }
    if (text.isEmpty) return;
    _input.clear();
    unawaited(_dm.send(widget.friend, text));
  }

  static const _clearChat = 1000;

  void _notify(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(text, style: const TextStyle(fontSize: 14))),
    );
  }

  Future<void> _confirmClear() async {
    final sure = await showSpyConfirm(
      context,
      palette: widget.palette,
      title: tr('Xóa toàn bộ tin nhắn?', 'Delete all messages?'),
      message: tr(
        'Tin nhắn sẽ bị xóa cho cả bạn và ${widget.friend}, không lấy lại được.',
        "Messages will be deleted for you and ${widget.friend}. This can't be undone.",
      ),
      confirmLabel: tr('Xóa tất cả', 'Delete all'),
    );
    if (!sure || await _dm.clear(widget.friend)) return;
    _notify(
      tr(
        'Chưa xóa được. Kiểm tra mạng rồi thử lại.',
        "Couldn't delete the messages. Check your connection and try again.",
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final friend = widget.friend;
    final member = _dm.memberFor(friend);
    final peer =
        c.peerPresenceFor(member?.id ?? '', username: member?.username) ??
        c.listeningFriends.where((f) => _peerName(f) == friend).firstOrNull;
    final listening = peer?.listening?.trim() ?? '';
    final calling = c.inVoiceCall && c.voiceRoomName == 'DM · $friend';
    final lines = _dm.threads[friend] ?? const <_DmLine>[];
    final online =
        peer != null ||
        (member != null &&
            (member.isOnline ||
                c.isUserOnline(member.id, username: member.username)));
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(c, p, member, listening, online, calling),
        if (listening.isNotEmpty) ...[
          const SizedBox(height: 10),
          _NowPlayingCard(
            palette: p,
            listening: listening,
            cover: peer?.listeningCover,
            onListen: () => unawaited(_listenAlong(context, c, listening)),
          ),
        ],
        if (calling) _buildCall(c, p, member),
        Expanded(child: _buildLines(p, lines)),
        for (final log in c.dmCallHistoryFor(friend).reversed.take(3))
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Text(
              '${log.text}, ${log.time}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: p.textSecondary),
            ),
          ),
        if (_iconPickerOpen)
          TextFieldTapRegion(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Align(
                alignment: widget.compact
                    ? Alignment.center
                    : Alignment.centerRight,
                child: VesperIconPicker(
                  palette: p,
                  isPremium: c.canChangeOutfit,
                  compact: widget.compact,
                  onPick: (icon) => insertVesperIcon(_input, icon),
                ),
              ),
            ),
          ),
        _PendingImageCard(
          image: _image,
          palette: p,
          margin: const EdgeInsets.only(bottom: 8),
        ),
        _buildComposer(c, p),
      ],
    );

    if (widget.compact) {
      return Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            8,
            4,
            8,
            MediaQuery.paddingOf(context).bottom + 4,
          ),
          child: body,
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: 28,
        rim: 5,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: body,
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    FerrumController c,
    SpyPalette p,
    SpyJamMember? member,
    String listening,
    bool online,
    bool calling,
  ) {
    final friend = widget.friend;
    return Row(
      children: [
        _RoundButton(
          palette: p,
          icon: Icons.arrow_back_rounded,
          tooltip: tr('Đóng đoạn chat', 'Close chat'),
          onTap: _dm.close,
          filled: false,
        ),
        const SizedBox(width: 2),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => showMemberProfileDialog(
              context,
              c,
              name: member?.displayName ?? friend,
              handle: member?.username ?? friend,
              role: tr('Thành viên', 'Member'),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              child: Row(
                children: [
                  _SpyAvatar(
                    palette: p,
                    name: friend,
                    url: member?.avatarUrl,
                    size: 48,
                    ringColor: listening.isEmpty ? null : p.accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          friend,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: spyDisplayStyle(p, size: 22),
                        ),
                        Text(
                          [
                            online
                                ? tr('Trực tuyến', 'Online')
                                : tr('Ngoại tuyến', 'Offline'),
                            if ((member?.username ?? '').isNotEmpty)
                              '@${member!.username}',
                          ].join(', '),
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
        if (!calling && c.isSpyJamFriend(member: member))
          _RoundButton(
            palette: p,
            icon: Icons.call_outlined,
            tooltip: tr('Gọi thoại', 'Voice call'),
            onTap: () =>
                c.startDmPrivateCall(friendName: friend, member: member),
            filled: false,
          ),
        Builder(
          builder: (anchor) => IconButton(
            tooltip: tr('Cài đặt đoạn chat', 'Chat settings'),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: Icon(Icons.settings_outlined, size: 21, color: p.textPrimary),
            onPressed: () async {
              final picked = await showSpyAnchoredPopover<int>(
                anchorContext: anchor,
                palette: p,
                alignRight: true,
                minWidth: 280,
                maxWidth: 320,
                items: [
                  SpyPopoverItem.header(
                    tr('Tự động hủy tin nhắn', 'Disappearing messages'),
                  ),
                  for (final (id, label) in [
                    (0, tr('Tắt (Giữ vĩnh viễn)', 'Off (keep forever)')),
                    (-1, tr('Tự hủy tức thì (30 giây)', 'After 30 seconds')),
                    (6, tr('Tự hủy sau 6 tiếng', 'After 6 hours')),
                    (12, tr('Tự hủy sau 12 tiếng', 'After 12 hours')),
                    (24, tr('Tự hủy sau 24 tiếng (1 ngày)', 'After 24 hours')),
                  ])
                    SpyPopoverItem(
                      value: id,
                      label: label,
                      selected: _dm.autoDeleteHours == id,
                    ),
                  const SpyPopoverItem.divider(),
                  SpyPopoverItem(
                    value: _clearChat,
                    label: tr('Xóa toàn bộ tin nhắn', 'Delete all messages'),
                    icon: Icons.delete_outline_rounded,
                    danger: true,
                  ),
                ],
              );
              if (picked == null || !mounted) return;
              if (picked == _clearChat) {
                await _confirmClear();
              } else if (!await _dm.setAutoDelete(picked)) {
                _notify(
                  tr(
                    'Chưa đổi được giờ tự hủy. Kiểm tra mạng rồi thử lại.',
                    "Couldn't change disappearing messages. Check your connection and try again.",
                  ),
                );
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCall(FerrumController c, SpyPalette p, SpyJamMember? member) {
    final selfName = c.authSession.displayName.trim().isEmpty
        ? tr('Bạn', 'You')
        : c.authSession.displayName.trim();
    Widget person(String name, String? url) => Column(
      children: [
        _SpyAvatar(
          palette: p,
          name: name,
          url: url,
          size: 72,
          ringColor: p.accent,
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: 110,
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: p.textPrimary),
          ),
        ),
      ],
    );
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              person(selfName, c.profileAvatarPath),
              const SizedBox(width: 16),
              person(widget.friend, member?.avatarUrl),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.dmCallAccepted ? p.accent : p.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                c.dmCallAccepted
                    ? tr('Đã chấp nhận · Đang kết nối', 'Accepted · Connected')
                    : tr('Đang đổ chuông...', 'Ringing...'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.dmCallAccepted ? p.accent : p.textSecondary,
                ),
              ),
            ],
          ),
          ValueListenableBuilder(
            valueListenable: c.voiceRoom,
            builder: (_, room, _) {
              if (room.videoCount > 0) {
                return const Padding(
                  padding: EdgeInsets.fromLTRB(8, 12, 8, 0),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: VoiceRoomStage(),
                  ),
                );
              }
              if (voiceRunsInBrowser && c.rustReady && !room.connected) {
                return ValueListenableBuilder(
                  valueListenable: voiceTab,
                  builder: (_, tab, _) {
                    final statusText = c.livekitStatus.trim();
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.surface.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                statusText.isNotEmpty
                                    ? statusText
                                    : (tab?.open == true
                                          ? tr(
                                              'Đàm thoại đang mở trong trình duyệt.',
                                              'Voice is open in your browser.',
                                            )
                                          : tr(
                                              'Mở tab trình duyệt để kết nối tiếng và mic.',
                                              'Open the browser tab to connect audio & mic.',
                                            )),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                            if (tab != null) ...[
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: tab.show,
                                style: FilledButton.styleFrom(
                                  backgroundColor: p.accent,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  minimumSize: const Size(0, 34),
                                ),
                                child: Text(
                                  tab.open
                                      ? tr('Mở lại tab', 'Reopen tab')
                                      : tr('Mở phòng thoại', 'Open voice'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                );
              }
              return const SizedBox.shrink();
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              _RoundButton(
                palette: p,
                icon: c.micMuted
                    ? Icons.mic_off_rounded
                    : Icons.mic_none_rounded,
                tooltip: c.micMuted
                    ? tr('Bật mic', 'Unmute mic')
                    : tr('Tắt mic', 'Mute mic'),
                onTap: c.toggleMicMute,
                filled: false,
                color: c.micMuted ? p.danger : null,
              ),
              _RoundButton(
                palette: p,
                icon: c.voiceDeafened
                    ? Icons.headset_off_rounded
                    : Icons.headphones_outlined,
                tooltip: tr('Tai nghe', 'Headphones'),
                onTap: c.toggleVoiceDeafened,
                filled: false,
                color: c.voiceDeafened ? p.danger : null,
              ),
              _RoundButton(
                palette: p,
                icon: c.cameraEnabled
                    ? Icons.videocam_rounded
                    : Icons.videocam_off_outlined,
                tooltip: c.cameraEnabled
                    ? tr('Tắt Camera', 'Turn camera off')
                    : tr('Bật Camera', 'Turn camera on'),
                onTap: c.toggleCamera,
                filled: false,
              ),
              _RoundButton(
                palette: p,
                icon: Icons.desktop_windows_outlined,
                tooltip: tr('Chia sẻ màn hình', 'Share screen'),
                onTap: () => _toggleScreenShare(context, c, p),
                filled: false,
              ),
              _RoundButton(
                palette: p,
                icon: Icons.tune_rounded,
                tooltip: tr(
                  'Cài đặt Thoại & Video',
                  'Voice and video settings',
                ),
                onTap: () => showVoiceVideoSettingsDialog(context, c),
                filled: false,
              ),
              _RoundButton(
                palette: p,
                icon: Icons.call_end_rounded,
                tooltip: tr('Kết thúc gọi', 'End call'),
                onTap: () => c.toggleVoiceCall(),
                filled: false,
                color: p.danger,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLines(SpyPalette p, List<_DmLine> lines) {
    if (lines.isEmpty && _dm.isLoading(widget.friend)) {
      return _SpyJamLoadingView(
        palette: p,
        title: tr('Đang mở đoạn chat', 'Opening the chat'),
        note: tr('Đang tải tin nhắn', 'Loading messages'),
      );
    }
    if (lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            tr(
              'Chưa có tin nhắn. Gửi lời chào ${widget.friend} nhé.',
              'No messages yet. Say hello to ${widget.friend}.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              height: 1.45,
              color: p.textSecondary,
            ),
          ),
        ),
      );
    }
    // Danh sách đảo chiều để luôn thấy tin mới nhất.
    return ListView.builder(
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.symmetric(vertical: 14),
      itemCount: lines.length,
      itemBuilder: (context, idx) {
        final line = lines[lines.length - 1 - idx];
        final callLog = _parseCallLogMessage(line.text);
        if (callLog != null) {
          return Center(
            child: Tooltip(
              message: _chatTime(line.sentAt),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.surfaceElevated,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      callLog.missed
                          ? Icons.phone_missed_rounded
                          : Icons.call_rounded,
                      size: 16,
                      color: callLog.missed ? p.danger : p.accent,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      callLog.label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final mine = line.mine;
        final image = _extractChatImageUrl(line.text);
        // Ảnh hiện ngay bên dưới nên không cần để lại đường dẫn.
        final text = line.text.replaceFirst('🖼️ $image', '').trim();
        final stickers = image == null ? stickerOnlyVesperIcons(text) : null;
        return Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Tooltip(
            message: _chatTime(line.sentAt),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              margin: EdgeInsets.only(
                top: 8,
                left: mine ? 36 : 0,
                right: mine ? 0 : 36,
              ),
              padding: stickers != null
                  ? const EdgeInsets.symmetric(horizontal: 4, vertical: 2)
                  : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: stickers != null
                  ? null
                  : BoxDecoration(
                      color: mine ? p.textPrimary : p.surfaceElevated,
                      borderRadius: BorderRadius.circular(20).copyWith(
                        bottomRight: mine ? const Radius.circular(4) : null,
                        bottomLeft: mine ? null : const Radius.circular(4),
                      ),
                    ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (stickers != null)
                    VesperStickerRow(icons: stickers)
                  else if (text.isNotEmpty)
                    Text.rich(
                      TextSpan(
                        children: _chatSpans(context, widget.controller, text),
                      ),
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.4,
                        color: mine ? p.canvas : p.textPrimary,
                      ),
                    ),
                  if (line.failed)
                    Semantics(
                      button: true,
                      child: InkWell(
                        onTap: () => _dm.retry(widget.friend, line),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            tr(
                              'Chưa gửi được. Bấm để gửi lại.',
                              'Not sent. Tap to try again.',
                            ),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: mine ? p.canvas : p.danger,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (image != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 200),
                          child: Image.network(
                            image,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            cacheWidth: 800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildComposer(FerrumController c, SpyPalette p) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(28),
      ),
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            const SizedBox(width: 6),
            Builder(
              builder: (btnCtx) => _RoundButton(
                palette: p,
                icon: Icons.add_rounded,
                tooltip: tr('Đính kèm', 'Attach'),
                filled: false,
                onTap: () async {
                  final choice = await showSpyAnchoredPopover<String>(
                    anchorContext: btnCtx,
                    palette: p,
                    openUpward: true,
                    minWidth: 210,
                    items: [
                      SpyPopoverItem<String>(
                        value: 'file',
                        label: tr('Tải Lên Tệp', 'Upload file'),
                        icon: Icons.upload_file_rounded,
                      ),
                      SpyPopoverItem<String>(
                        value: 'image',
                        label: tr('Gửi Ảnh', 'Send image'),
                        icon: Icons.image_outlined,
                      ),
                      SpyPopoverItem<String>(
                        value: 'album',
                        label: tr('Chia sẻ Album', 'Share album'),
                        icon: Icons.album_outlined,
                      ),
                    ],
                  );
                  if (!mounted || choice == null) return;
                  if (choice == 'album') {
                    await _showShareAlbumPicker(
                      context,
                      c,
                      p,
                      onPick: (alb) {
                        _input.text = tr(
                          '💿 Album: ${alb.name} (${alb.trackCount} bài)',
                          '💿 Album: ${alb.name} (${alb.trackCount} songs)',
                        );
                        _send();
                      },
                    );
                  } else if (choice == 'image') {
                    final path = await Win32Bridge.pickImageFile();
                    if (path != null && path.isNotEmpty) {
                      if (mounted) _image.pick(path);
                    }
                  } else if (choice == 'file') {
                    final path = await Win32Bridge.pickAudioFile();
                    if (path != null && path.isNotEmpty) {
                      final fileName = path.split(RegExp(r'[/\\]')).last;
                      final cdnUrl = await c.uploadFileToR2(
                        scope: 'dm',
                        filePath: path,
                      );
                      if (cdnUrl == null) {
                        _notify(c.uploadError);
                        return;
                      }
                      _input.text = '📎 $fileName — $cdnUrl';
                    }
                  }
                },
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Focus(
                onKeyEvent: (node, event) {
                  if (_isPasteKey(event)) unawaited(_image.paste(c));
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  controller: _input,
                  onSubmitted: (_) => _send(),
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  style: TextStyle(fontSize: 16, color: p.textPrimary),
                  decoration: _bareInput(p, tr('Nhắn tin', 'Message')),
                ),
              ),
            ),
            _RoundButton(
              palette: p,
              icon: Icons.sentiment_satisfied_alt_rounded,
              tooltip: tr('Icon Vesper', 'Vesper icons'),
              selected: _iconPickerOpen,
              filled: _iconPickerOpen,
              onTap: () => setState(() => _iconPickerOpen = !_iconPickerOpen),
            ),
            const SizedBox(width: 4),
            _RoundButton(
              palette: p,
              icon: Icons.arrow_forward_rounded,
              tooltip: tr('Gửi tin nhắn', 'Send message'),
              onTap: _send,
              accent: true,
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

({String label, bool missed})? _parseCallLogMessage(String raw) {
  const prefix = '__spytify_call_log__:';
  final trimmed = raw.trim();
  if (!trimmed.startsWith(prefix)) return null;
  final jsonPart = trimmed.substring(prefix.length).trim();
  try {
    final decoded = jsonDecode(jsonPart);
    if (decoded is! Map) return null;
    final status = (decoded['status'] ?? '').toString().toLowerCase();
    final sec = (decoded['durationSec'] as num?)?.toInt() ?? 0;
    final dur = '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';
    return switch (status) {
      'active' => (
        label: tr('Đang gọi thoại', 'Voice call started'),
        missed: false,
      ),
      'missed' => (label: tr('Cuộc gọi nhỡ', 'Missed call'), missed: true),
      'declined' => (
        label: tr('Cuộc gọi bị từ chối', 'Call declined'),
        missed: true,
      ),
      'ended' => (
        label: sec > 0
            ? tr('Cuộc gọi thoại · $dur', 'Voice call · $dur')
            : tr('Cuộc gọi thoại đã kết thúc', 'Voice call ended'),
        missed: false,
      ),
      _ => (label: tr('Cuộc gọi thoại', 'Voice call'), missed: false),
    };
  } catch (_) {
    return (label: tr('Cuộc gọi thoại', 'Voice call'), missed: false);
  }
}
