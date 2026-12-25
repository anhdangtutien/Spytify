part of '../spyjam_screen.dart';

typedef _DmLine = ({String sender, String text, String time});

/// Các đoạn tin nhắn riêng, dùng chung cho danh sách bên trái và khung chat.
class _DirectMessages extends ChangeNotifier {
  _DirectMessages(this.controller);

  final FerrumController controller;
  final Map<String, List<_DmLine>> threads = {};
  String? activeFriend;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  SpyJamMember? memberFor(String friend) {
    final clean = friend.trim().toLowerCase();
    return controller.spyMembers
        .where(
          (m) =>
              m.displayName.trim().toLowerCase() == clean ||
              m.username.trim().toLowerCase() == clean,
        )
        .firstOrNull;
  }

  void open(String friend) {
    activeFriend = friend;
    notifyListeners();
    final c = controller;
    final target = memberFor(friend);
    if (target == null || !c.authSession.authenticated || !c.rustReady) return;
    unawaited(
      c.fetchDmMessages(target.id).then((messages) {
        if (_disposed || messages.isEmpty) return;
        final self = c.authSession.displayName.trim().toLowerCase();
        threads[friend] = [
          for (final m in messages)
            (
              sender: m.senderName.trim().toLowerCase() == self
                  ? 'Bạn'
                  : m.senderName,
              text: m.body,
              time: m.createdAt,
            ),
        ];
        notifyListeners();
      }),
    );
  }

  void close() {
    if (activeFriend == null) return;
    activeFriend = null;
    notifyListeners();
  }

  void clear(String friend) {
    threads[friend]?.clear();
    notifyListeners();
  }

  void send(String friend, String text) {
    final now = TimeOfDay.now();
    final stamp =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    threads.putIfAbsent(friend, () => []).add((
      sender: 'Bạn',
      text: text,
      time: stamp,
    ));
    notifyListeners();
    final target = memberFor(friend);
    if (target != null &&
        controller.authSession.authenticated &&
        controller.rustReady) {
      unawaited(controller.sendDmMessage(target.id, text));
    }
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
    final names = {
      ...messages.threads.keys,
      ?messages.activeFriend,
      for (final m in controller.spyMembers)
        if (controller.spyFriendUsernames.contains(m.username.toLowerCase()))
          m.displayName,
    };
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Text('Tin nhắn', style: spyDisplayStyle(p, size: 24)),
        const SizedBox(height: 8),
        if (names.isEmpty)
          Text(
            'Kết bạn để bắt đầu nhắn tin.',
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

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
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
        () => _addFriendNotice = 'Nhập @tên của người bạn muốn kết bạn.',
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
    if (c.spySentRequestUsernames.contains(targetHandle)) {
      setState(
        () => _addFriendNotice = 'Đã gửi lời mời đến $targetLabel trước đó.',
      );
      return;
    }
    if (match == null && c.rustReady) {
      setState(
        () => _addFriendNotice = 'Không tìm thấy ai tên @$targetHandle.',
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
          ? 'Chưa gửi được lời mời tới $targetLabel. Kiểm tra mạng rồi thử lại.'
          : invitedMe
          ? 'Bạn và $targetLabel đã là bạn bè.'
          : 'Đã gửi lời mời kết bạn tới $targetLabel.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.messages.activeFriend;
    return LayoutBuilder(
      builder: (context, box) {
        final chat = active == null
            ? null
            : _DmConversation(
                key: ValueKey('dm-$active'),
                controller: widget.controller,
                palette: widget.palette,
                messages: widget.messages,
                friend: active,
              );
        // Không đủ chỗ cho hai cột thì đoạn chat thay chỗ danh sách.
        if (chat != null && (widget.compact || box.maxWidth < 860)) {
          return Padding(
            padding: widget.compact
                ? const EdgeInsets.symmetric(horizontal: 12)
                : const EdgeInsets.only(left: 16),
            child: chat,
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _buildMain(context)),
            if (chat != null) SizedBox(width: 340, child: chat),
          ],
        );
      },
    );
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
    final others = [
      for (final m in c.spyMembers)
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
    final requestCount = received.length + c.joinRequests.length;
    final query = _addFriendQuery
        .trim()
        .replaceFirst(RegExp(r'^@+'), '')
        .toLowerCase();
    final searching = query.isNotEmpty;
    final shown = searching
        ? [
            for (final m in others)
              if (m.username.toLowerCase().contains(query) ||
                  m.displayName.toLowerCase().contains(query))
                m,
          ]
        : switch (_tab) {
            _FriendTab.online => online,
            _FriendTab.all => friends,
            _FriendTab.requests ||
            _FriendTab.community => const <SpyJamMember>[],
          };
    final emptyText = searching
        ? 'Không thấy ai tên này.'
        : _tab == _FriendTab.online
        ? 'Chưa có bạn bè nào trực tuyến.'
        : 'Bạn chưa có bạn bè nào. Nhập @tên ở trên để kết bạn.';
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
            'Bạn bè đang nghe',
            style: spyDisplayStyle(p, size: widget.compact ? 28 : 38),
          ),
          const SizedBox(height: 12),
          if (listening.isEmpty)
            Text(
              'Chưa có ai mở nhạc. Khi bạn bè nghe bài nào, bài đó hiện ở đây.',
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.surfaceElevated,
                borderRadius: BorderRadius.circular(26),
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Row(
                  children: [
                    for (final (tab, label) in [
                      (_FriendTab.online, 'Trực tuyến ${online.length}'),
                      (_FriendTab.all, 'Tất cả ${friends.length}'),
                      (_FriendTab.requests, 'Lời mời $requestCount'),
                      (_FriendTab.community, 'Cộng đồng'),
                    ])
                      SpyChoicePill(
                        palette: p,
                        label: label,
                        selected: _tab == tab,
                        onTap: () => setState(() => _tab = tab),
                      ),
                  ],
                ),
              ),
            ),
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
    if (received.isEmpty && sent.isEmpty && c.joinRequests.isEmpty)
      _note(p, 'Chưa có lời mời nào.'),
    if (received.isNotEmpty) ...[
      _sectionTitle(p, 'Lời mời nhận được'),
      for (final m in received) _buildRow(c, p, m),
    ],
    if (c.joinRequests.isNotEmpty) ...[
      _sectionTitle(p, 'Xin vào máy chủ của bạn'),
      for (final request in c.joinRequests) _buildJoinRequest(c, p, request),
    ],
    if (sent.isNotEmpty) ...[
      _sectionTitle(p, 'Đã gửi'),
      for (final m in sent) _buildRow(c, p, m),
    ],
  ];

  Widget _buildJoinRequest(
    FerrumController c,
    SpyPalette p,
    SpyJoinRequest request,
  ) {
    void answer(bool accept) => unawaited(
      _try(
        c.answerJoinRequest(request, accept: accept),
        'Chưa trả lời được yêu cầu này. Kiểm tra mạng rồi thử lại.',
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          _SpyAvatar(palette: p, name: request.displayName),
          const SizedBox(width: 14),
          Expanded(
            child: _twoLines(
              p,
              request.displayName,
              'Muốn vào ${request.serverName}',
            ),
          ),
          const SizedBox(width: 10),
          SpyPillButton(
            palette: p,
            label: 'Đồng ý',
            height: 44,
            onTap: () => answer(true),
          ),
          _RoundButton(
            palette: p,
            icon: Icons.close_rounded,
            tooltip: 'Từ chối',
            onTap: () => answer(false),
            filled: false,
          ),
        ],
      ),
    );
  }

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
    if (c.communitiesLoading) return [_note(p, 'Đang tải cộng đồng...')];
    if (!c.communitiesFailed) {
      return [
        _note(
          p,
          c.authSession.authenticated
              ? 'Chưa có cộng đồng nào. Tạo máy chủ rồi bật "Hiện trong Cộng đồng" để mọi người xin vào.'
              : 'Đăng nhập để xem và xin vào các cộng đồng.',
        ),
      ];
    }
    return [
      _note(p, 'Chưa tải được danh sách cộng đồng.'),
      Align(
        alignment: Alignment.centerLeft,
        child: SpyPillButton(
          palette: p,
          label: 'Thử lại',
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
        ? ('Mở', () => widget.onOpenServer(item.id))
        : item.requested
        ? (
            'Hủy yêu cầu',
            () => unawaited(
              _try(
                c.cancelJoinRequest(item.id),
                'Chưa hủy được yêu cầu. Kiểm tra mạng rồi thử lại.',
              ),
            ),
          )
        : item.full
        ? ('Đã đầy', null)
        : (
            'Xin vào',
            () => unawaited(
              _try(
                c.requestJoinCommunity(item.id),
                'Chưa gửi được yêu cầu vào ${item.name}. Kiểm tra mạng rồi thử lại.',
              ),
            ),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          SpyServerIcon(
            palette: p,
            name: item.name,
            icon: item.icon,
            official: item.official,
            size: 56,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: _twoLines(
              p,
              item.name,
              [
                if (item.requested && !joined) 'Đang chờ duyệt',
                '${item.memberCount} thành viên',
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
              onChanged: (v) => setState(() {
                _addFriendQuery = v;
                _addFriendNotice = null;
              }),
              onSubmitted: (_) => _submitFriendRequest(c),
              style: TextStyle(fontSize: 16, color: p.textPrimary),
              decoration: _bareInput(
                p,
                widget.compact
                    ? 'Thêm bạn @tên'
                    : 'Tìm hoặc thêm bạn bằng @tên',
              ),
            ),
          ),
          if (_addFriendQuery.isNotEmpty)
            _RoundButton(
              palette: p,
              icon: Icons.close_rounded,
              tooltip: 'Xóa',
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
            child: const Text(
              'Kết bạn',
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
        ? 'Đang nghe $listening'
        : thought.isNotEmpty
        ? thought
        : (m.isOnline ? 'Trực tuyến' : 'Ngoại tuyến');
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
                  label: 'Chấp nhận',
                  height: 44,
                  onTap: () => unawaited(
                    _try(
                      c.acceptFriendRequest(handle),
                      'Chưa chấp nhận được lời mời. Kiểm tra mạng rồi thử lại.',
                    ),
                  ),
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.close_rounded,
                  tooltip: 'Từ chối',
                  onTap: () => unawaited(c.removeFriendOrRequest(handle)),
                  filled: false,
                ),
              ] else if (sent) ...[
                SpyPillButton(
                  palette: p,
                  label: 'Thu hồi',
                  height: 44,
                  onTap: () => unawaited(c.removeFriendOrRequest(handle)),
                ),
              ] else
                SpyPillButton(
                  palette: p,
                  label: 'Kết bạn',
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

/// Đoạn chat riêng với một người bạn.
class _DmConversation extends StatefulWidget {
  const _DmConversation({
    super.key,
    required this.controller,
    required this.palette,
    required this.messages,
    required this.friend,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final _DirectMessages messages;
  final String friend;

  @override
  State<_DmConversation> createState() => _DmConversationState();
}

class _DmConversationState extends State<_DmConversation> {
  final TextEditingController _input = TextEditingController();
  String _autoDeleteMode = 'Tắt (Giữ vĩnh viễn)';

  _DirectMessages get _dm => widget.messages;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    _dm.send(widget.friend, text);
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
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: 36,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(c, p, member, listening, online, calling),
                if (listening.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Tooltip(
                    message: 'Phát bài $listening',
                    child: SpyPillButton(
                      palette: p,
                      label: 'Nghe cùng',
                      icon: Icons.graphic_eq_rounded,
                      primary: true,
                      onTap: () =>
                          unawaited(_listenAlong(context, c, listening)),
                    ),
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
                _buildComposer(c, p),
              ],
            ),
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
          tooltip: 'Đóng đoạn chat',
          onTap: _dm.close,
          filled: false,
        ),
        const SizedBox(width: 2),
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
                listening.isNotEmpty
                    ? listening
                    : (online ? 'Trực tuyến' : 'Ngoại tuyến'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: p.textSecondary),
              ),
            ],
          ),
        ),
        if (!calling)
          _RoundButton(
            palette: p,
            icon: Icons.call_outlined,
            tooltip: 'Gọi thoại',
            onTap: () =>
                c.startDmPrivateCall(friendName: friend, member: member),
            filled: false,
          ),
        Builder(
          builder: (anchor) => IconButton(
            tooltip: 'Cài đặt đoạn chat',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: Icon(Icons.settings_outlined, size: 21, color: p.textPrimary),
            onPressed: () async {
              final picked = await showSpyAnchoredPopover<String>(
                anchorContext: anchor,
                palette: p,
                alignRight: true,
                minWidth: 280,
                maxWidth: 320,
                items: [
                  const SpyPopoverItem.header('Tự động hủy tin nhắn'),
                  for (final option in const [
                    'Tắt (Giữ vĩnh viễn)',
                    'Tự hủy tức thì (30 giây)',
                    'Tự hủy sau 6 tiếng',
                    'Tự hủy sau 12 tiếng',
                    'Tự hủy sau 24 tiếng (1 ngày)',
                  ])
                    SpyPopoverItem(
                      value: option,
                      label: option,
                      selected: _autoDeleteMode == option,
                    ),
                  const SpyPopoverItem.divider(),
                  const SpyPopoverItem(
                    value: 'clear',
                    label: 'Xóa toàn bộ tin nhắn',
                    icon: Icons.delete_outline_rounded,
                    danger: true,
                  ),
                ],
              );
              if (picked == null || !mounted) return;
              if (picked == 'clear') {
                _dm.clear(friend);
              } else {
                setState(() => _autoDeleteMode = picked);
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCall(FerrumController c, SpyPalette p, SpyJamMember? member) {
    final selfName = c.authSession.displayName.trim().isEmpty
        ? 'Bạn'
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
          ValueListenableBuilder(
            valueListenable: c.voiceRoom,
            builder: (_, room, _) => room.videoCount == 0
                ? const SizedBox.shrink()
                : const Padding(
                    padding: EdgeInsets.fromLTRB(8, 12, 8, 0),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: VoiceRoomStage(),
                    ),
                  ),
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
                tooltip: c.micMuted ? 'Bật mic' : 'Tắt mic',
                onTap: c.toggleMicMute,
                filled: false,
                color: c.micMuted ? p.danger : null,
              ),
              _RoundButton(
                palette: p,
                icon: c.voiceDeafened
                    ? Icons.headset_off_rounded
                    : Icons.headphones_outlined,
                tooltip: 'Tai nghe',
                onTap: c.toggleVoiceDeafened,
                filled: false,
                color: c.voiceDeafened ? p.danger : null,
              ),
              _RoundButton(
                palette: p,
                icon: c.cameraEnabled
                    ? Icons.videocam_rounded
                    : Icons.videocam_off_outlined,
                tooltip: c.cameraEnabled ? 'Tắt Camera' : 'Bật Camera',
                onTap: c.toggleCamera,
                filled: false,
              ),
              _RoundButton(
                palette: p,
                icon: Icons.desktop_windows_outlined,
                tooltip: 'Chia sẻ màn hình',
                onTap: () => _toggleScreenShare(context, c, p),
                filled: false,
              ),
              _RoundButton(
                palette: p,
                icon: Icons.tune_rounded,
                tooltip: 'Cài đặt Thoại & Video',
                onTap: () => showVoiceVideoSettingsDialog(context, c),
                filled: false,
              ),
              _RoundButton(
                palette: p,
                icon: Icons.call_end_rounded,
                tooltip: 'Kết thúc gọi',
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
    if (lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Chưa có tin nhắn. Gửi lời chào ${widget.friend} nhé.',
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
      padding: const EdgeInsets.symmetric(vertical: 14),
      itemCount: lines.length,
      itemBuilder: (context, idx) {
        final line = lines[lines.length - 1 - idx];
        final mine = line.sender == 'Bạn';
        final image = _extractChatImageUrl(line.text);
        return Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Tooltip(
            message: line.time,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              margin: EdgeInsets.only(
                top: 8,
                left: mine ? 36 : 0,
                right: mine ? 0 : 36,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: mine ? p.textPrimary : p.surfaceElevated,
                borderRadius: BorderRadius.circular(20).copyWith(
                  bottomRight: mine ? const Radius.circular(4) : null,
                  bottomLeft: mine ? null : const Radius.circular(4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.text,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.4,
                      color: mine ? p.canvas : p.textPrimary,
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
                tooltip: 'Đính kèm',
                filled: false,
                onTap: () async {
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
                        _input.text =
                            '💿 Album: ${alb.name} (${alb.trackCount} bài)';
                        _send();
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
                      _input.text = cdnUrl != null
                          ? '🖼️ $cdnUrl'
                          : '🖼️ [Ảnh] $fileName';
                      _send();
                    }
                  } else if (choice == 'Tải Lên Tệp') {
                    final path = await Win32Bridge.pickAudioFile();
                    if (path != null && path.isNotEmpty) {
                      final fileName = path.split(RegExp(r'[/\\]')).last;
                      final cdnUrl = await c.uploadFileToR2(
                        scope: 'dm',
                        filePath: path,
                      );
                      _input.text = cdnUrl != null
                          ? '📎 $fileName — $cdnUrl'
                          : '📎 [Tệp] $fileName';
                    }
                  }
                },
              ),
            ),
            const SizedBox(width: 4),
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
                          _input.text = '🖼️ $url';
                          _send();
                        },
                      ),
                    );
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  controller: _input,
                  onSubmitted: (_) => _send(),
                  style: TextStyle(fontSize: 16, color: p.textPrimary),
                  decoration: _bareInput(p, 'Nhắn tin'),
                ),
              ),
            ),
            _RoundButton(
              palette: p,
              icon: Icons.arrow_forward_rounded,
              tooltip: 'Gửi tin nhắn',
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
