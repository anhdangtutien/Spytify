part of '../spyjam_screen.dart';

class _ChatPane extends StatefulWidget {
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
    this.compact = false,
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

  /// Trên điện thoại, tên kênh và các nút nằm ở phần đầu trang bên ngoài.
  final bool compact;

  @override
  State<_ChatPane> createState() => _ChatPaneState();
}

class _ChatPaneState extends State<_ChatPane> {
  final ScrollController _scrollCtrl = ScrollController();
  static final Map<String, double> _savedScrollOffsets = {};
  bool _showJumpToLatest = false;
  String? _lastRoomKey;
  int _lastMessageCount = 0;

  FerrumController get controller => widget.controller;
  SpyPalette get palette => widget.palette;
  String get serverName => widget.serverName;
  SpyJamChannelDto? get channel => widget.channel;
  TextEditingController get msgCtrl => widget.msgCtrl;
  SpyJamMessageDto? get replyingTo => widget.replyingTo;
  bool get showMembers => widget.showMembers;
  bool get viewingVoiceStage => widget.viewingVoiceStage;
  bool get watchPartyOpen => widget.watchPartyOpen;
  bool get screenSharing => widget.screenSharing;
  bool get deafened => widget.deafened;
  bool get cameraOn => widget.cameraOn;
  ValueChanged<SpyJamMessageDto> get onReply => widget.onReply;
  VoidCallback get onCancelReply => widget.onCancelReply;
  Future<void> Function() get onSend => widget.onSend;
  VoidCallback get onToggleMembers => widget.onToggleMembers;
  VoidCallback get onToggleWatchParty => widget.onToggleWatchParty;
  VoidCallback get onToggleScreenShare => widget.onToggleScreenShare;
  VoidCallback get onToggleDeafen => widget.onToggleDeafen;
  VoidCallback get onToggleCamera => widget.onToggleCamera;
  VoidCallback get onOpenVoiceStage => widget.onOpenVoiceStage;
  VoidCallback get onMinimizeVoiceStage => widget.onMinimizeVoiceStage;
  ValueChanged<String> get onUnavailable => widget.onUnavailable;

  String get _roomKey =>
      '${widget.controller.activeServerId ?? ''}::${widget.channel?.id ?? ''}';

  @override
  void initState() {
    super.initState();
    _lastRoomKey = _roomKey;
    _lastMessageCount = widget.controller.spyMessages.length;
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _restoreOrJumpToBottom(forceBottomIfUnseen: true);
    });
  }

  @override
  void didUpdateWidget(covariant _ChatPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final key = _roomKey;
    final msgCount = widget.controller.spyMessages.length;
    if (key != _lastRoomKey) {
      if (_lastRoomKey != null && _scrollCtrl.hasClients) {
        _savedScrollOffsets[_lastRoomKey!] = _scrollCtrl.offset;
      }
      _lastRoomKey = key;
      _lastMessageCount = msgCount;
      _showJumpToLatest = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restoreOrJumpToBottom(forceBottomIfUnseen: true);
      });
    } else if (msgCount != _lastMessageCount) {
      final grew = msgCount > _lastMessageCount;
      final hadNone = _lastMessageCount == 0 && msgCount > 0;
      _lastMessageCount = msgCount;
      if (hadNone) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _restoreOrJumpToBottom(forceBottomIfUnseen: true);
        });
      } else if (grew && !_showJumpToLatest) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _jumpToLatest(animate: true);
        });
      }
    }
  }

  @override
  void dispose() {
    if (_lastRoomKey != null && _scrollCtrl.hasClients) {
      _savedScrollOffsets[_lastRoomKey!] = _scrollCtrl.offset;
    }
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    _savedScrollOffsets[_roomKey] = _scrollCtrl.offset;
    final distFromBottom =
        _scrollCtrl.position.maxScrollExtent - _scrollCtrl.offset;
    final shouldShow = distFromBottom > 140;
    if (shouldShow != _showJumpToLatest && mounted) {
      setState(() => _showJumpToLatest = shouldShow);
    }
  }

  void _restoreOrJumpToBottom({required bool forceBottomIfUnseen}) {
    if (!_scrollCtrl.hasClients) return;
    final max = _scrollCtrl.position.maxScrollExtent;
    final saved = _savedScrollOffsets[_roomKey];
    if (saved != null) {
      final target = saved.clamp(0.0, max);
      _scrollCtrl.jumpTo(target);
      final shouldShow = (max - target) > 140;
      if (shouldShow != _showJumpToLatest && mounted) {
        setState(() => _showJumpToLatest = shouldShow);
      }
    } else if (forceBottomIfUnseen) {
      _scrollCtrl.jumpTo(max);
      if (_showJumpToLatest && mounted) {
        setState(() => _showJumpToLatest = false);
      }
    }
  }

  void _jumpToLatest({bool animate = true}) {
    if (!_scrollCtrl.hasClients) return;
    final max = _scrollCtrl.position.maxScrollExtent;
    if (animate) {
      _scrollCtrl.animateTo(
        max,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollCtrl.jumpTo(max);
    }
    if (_showJumpToLatest && mounted) {
      setState(() => _showJumpToLatest = false);
    }
  }

  Future<void> _showComposerPlusMenu(
    BuildContext buttonContext,
    SpyPalette p,
    List<({String value, String label})> items,
    ValueChanged<String> onSelected,
  ) async {
    IconData iconFor(String value) => switch (value) {
      'file' => Icons.upload_file_rounded,
      'image' => Icons.image_outlined,
      'album' => Icons.album_outlined,
      'track' => Icons.music_note_rounded,
      _ => Icons.add_rounded,
    };
    final choice = await showSpyAnchoredPopover<String>(
      anchorContext: buttonContext,
      palette: p,
      openUpward: true,
      minWidth: 230,
      items: [
        for (final item in items)
          SpyPopoverItem<String>(
            value: item.value,
            label: item.label,
            icon: iconFor(item.value),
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
        : 'Khách';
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
        // Chừa chỗ cho menu và trình phát nổi trên điện thoại.
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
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
                  if (!widget.compact)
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
                        : screenSharing
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 82),
                            child: Column(
                              children: [
                                Expanded(
                                  child: _LiveScreenShareView(
                                    controller: c,
                                    palette: p,
                                    selfName: selfName,
                                    onStopShare: onToggleScreenShare,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _buildAudienceStrip(p, c, selfName),
                              ],
                            ),
                          )
                        : (c.isRadioBotActive && c.radioBotScreenSharing)
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 82),
                            child: Column(
                              children: [
                                Expanded(
                                  child: _BotLiveScreenShareView(
                                    controller: c,
                                    palette: p,
                                    onStopShare: c.stopRadioBotScreenShare,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _buildAudienceStrip(
                                  p,
                                  c,
                                  selfName,
                                  botSharing: true,
                                ),
                              ],
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(24, 20, 24, 92),
                            child: c.isRadioBotActive
                                ? Wrap(
                                    spacing: 16,
                                    runSpacing: 16,
                                    alignment: WrapAlignment.center,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 320,
                                        child: _buildSelfVoiceCard(
                                          p,
                                          c,
                                          selfName,
                                        ),
                                      ),
                                      SizedBox(
                                        width: 320,
                                        child: _RadioBotVoiceCard(
                                          controller: c,
                                          palette: p,
                                        ),
                                      ),
                                    ],
                                  )
                                : ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 520,
                                    ),
                                    child: _buildSelfVoiceCard(p, c, selfName),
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
                            Tooltip(
                              message: 'Rời phòng',
                              child: Material(
                                color: p.danger,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () {
                                    c.toggleVoiceCall();
                                    onMinimizeVoiceStage();
                                  },
                                  child: const SizedBox(
                                    width: 38,
                                    height: 38,
                                    child: Icon(
                                      Icons.call_end_rounded,
                                      size: 17,
                                      color: Colors.white,
                                    ),
                                  ),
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

    return Column(
      children: [
        if (!widget.compact)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 0, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '# $name',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        topic,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SpyPillButton(
                  palette: p,
                  label: 'Mời bạn',
                  icon: Icons.add_rounded,
                  height: 44,
                  onTap: () => showSpyJamInviteDialog(
                    context,
                    c,
                    p,
                    isVoice: false,
                    channelName: serverName,
                  ),
                ),
                const SizedBox(width: 8),
                _RoundButton(
                  palette: p,
                  icon: c.pinnedMessageIds.isEmpty
                      ? Icons.push_pin_outlined
                      : Icons.push_pin_rounded,
                  tooltip: 'Tin nhắn đã ghim',
                  onTap: () => _showPinnedMessagesDialog(context, c, p),
                ),
                const SizedBox(width: 8),
                _RoundButton(
                  palette: p,
                  icon: Icons.people_outline_rounded,
                  tooltip: showMembers ? 'Ẩn thành viên' : 'Hiện thành viên',
                  selected: showMembers,
                  onTap: onToggleMembers,
                ),
              ],
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              c.spyMessages.isEmpty
                  ? Center(
                      child: c.spyMessagesLoading
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: p.accent,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  'Đang tải tin nhắn...',
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            )
                          : SingleChildScrollView(
                              child: _ChannelWelcome(
                                controller: c,
                                palette: p,
                                message:
                                    'Kênh #$name chưa có tin nhắn nào. Gửi lời chào đầu tiên nhé.',
                              ),
                            ),
                    )
                  : ListView.builder(
                      controller: _scrollCtrl,
                      padding: EdgeInsets.fromLTRB(
                        widget.compact ? 8 : 12,
                        8,
                        8,
                        12,
                      ),
                      itemCount: c.spyMessages.length + 1,
                      itemBuilder: (context, idx) {
                        if (idx == 0) {
                          return _ChannelWelcome(
                            controller: c,
                            palette: p,
                            message: 'Bạn đang ở kênh #$name.',
                          );
                        }
                        final m = c.spyMessages[idx - 1];
                        final senderLower = m.senderName.trim().toLowerCase();
                        final matched = c.spyMembers
                            .where(
                              (mem) =>
                                  mem.displayName.trim().toLowerCase() ==
                                      senderLower ||
                                  mem.username.trim().toLowerCase() ==
                                      senderLower,
                            )
                            .firstOrNull;
                        final selfNameLower = c.authSession.authenticated
                            ? c.authSession.displayName.trim().toLowerCase()
                            : '';
                        final isSelf =
                            selfNameLower.isNotEmpty &&
                            senderLower == selfNameLower;
                        final avatarUrl =
                            (matched?.avatarUrl != null &&
                                matched!.avatarUrl!.isNotEmpty)
                            ? matched.avatarUrl
                            : (isSelf ? c.profileAvatarPath : null);
                        return _MessageTile(
                          message: m,
                          palette: p,
                          controller: c,
                          avatarUrl: avatarUrl,
                          roleBadge: matched?.roleLabel,
                          pinned: c.pinnedMessageIds.contains(m.id),
                          onTogglePin: () => c.togglePinSpyJamMessage(m.id),
                          onReply: () => onReply(m),
                        );
                      },
                    ),
              if (_showJumpToLatest && c.spyMessages.isNotEmpty)
                Positioned(
                  right: 16,
                  bottom: 14,
                  child: AnimatedOpacity(
                    opacity: _showJumpToLatest ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 160),
                    child: _RoundButton(
                      palette: p,
                      icon: Icons.arrow_downward_rounded,
                      tooltip: 'Nhảy đến hiện tại',
                      selected: true,
                      onTap: () => _jumpToLatest(animate: true),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (replyingTo != null)
          Container(
            margin: const EdgeInsets.fromLTRB(20, 0, 8, 6),
            padding: const EdgeInsets.only(left: 14),
            decoration: BoxDecoration(
              color: p.surfaceElevated,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: [
                Icon(Icons.reply_rounded, size: 20, color: p.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Đang trả lời ${replyingTo!.senderName}: ${replyingTo!.body}',
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.close_rounded,
                  tooltip: 'Bỏ trả lời',
                  onTap: onCancelReply,
                  filled: false,
                ),
              ],
            ),
          ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: msgCtrl,
          builder: (context, value, _) {
            final raw = value.text.trimLeft();
            final lower = raw.toLowerCase();
            final pfx = c.customBotPrefix;
            String? filter;
            if (lower == '${pfx}pa' ||
                lower == '${pfx}playalbum' ||
                lower == '/pa' ||
                lower == '/playalbum') {
              filter = '';
            } else if (lower.startsWith('${pfx}pa ') ||
                lower.startsWith('/pa ')) {
              filter = raw.substring(4).trim().toLowerCase();
            } else if (lower.startsWith('${pfx}playalbum ') ||
                lower.startsWith('/playalbum ')) {
              filter = raw.substring(11).trim().toLowerCase();
            }
            if (filter == null) {
              final activePfx = lower.startsWith(pfx)
                  ? pfx
                  : (lower.startsWith('/') ? '/' : null);
              if (activePfx == null) return const SizedBox.shrink();
              final botCommands = [
                (
                  cmd: '${activePfx}p',
                  args: '<tên bài / link YouTube>',
                  desc: 'Phát bài hát trong phòng thoại',
                  needsArg: true,
                ),
                (
                  cmd: '${activePfx}play',
                  args: '<tên bài / link YouTube>',
                  desc: 'Phát nhạc trên YouTube trong phòng thoại',
                  needsArg: true,
                ),
                (
                  cmd: '${activePfx}pa',
                  args: '<tên album>',
                  desc: 'Mở danh sách & phát album của bạn',
                  needsArg: true,
                ),
                (
                  cmd: '${activePfx}playalbum',
                  args: '<tên album>',
                  desc: 'Phát toàn bộ album trong phòng thoại',
                  needsArg: true,
                ),
                (
                  cmd: '${activePfx}skip',
                  args: '',
                  desc: 'Chuyển sang bài tiếp theo trong hàng đợi',
                  needsArg: false,
                ),
                (
                  cmd: '${activePfx}queue',
                  args: '',
                  desc: 'Xem danh sách bài sắp phát của bot',
                  needsArg: false,
                ),
                (
                  cmd: '${activePfx}np',
                  args: '',
                  desc: 'Xem bài hát bot đang phát',
                  needsArg: false,
                ),
                (
                  cmd: '${activePfx}pause',
                  args: '',
                  desc: 'Tạm dừng nhạc bot',
                  needsArg: false,
                ),
                (
                  cmd: '${activePfx}resume',
                  args: '',
                  desc: 'Tiếp tục phát nhạc bot',
                  needsArg: false,
                ),
                (
                  cmd: '${activePfx}stop',
                  args: '',
                  desc: 'Dừng phát nhạc bot',
                  needsArg: false,
                ),
                (
                  cmd: '${activePfx}share',
                  args: '',
                  desc: 'Bật/tắt Bot chia sẻ màn hình luồng live',
                  needsArg: false,
                ),
              ];
              final cmdQuery = lower.split(RegExp(r'\s+')).first;
              final matchedCmds = botCommands
                  .where((item) => item.cmd.startsWith(cmdQuery))
                  .toList();
              if (matchedCmds.isEmpty) return const SizedBox.shrink();
              return Container(
                margin: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                decoration: BoxDecoration(
                  color: p.dialogSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: p.borderStrong),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                      child: Row(
                        children: [
                          Icon(
                            Icons.terminal_rounded,
                            size: 14,
                            color: p.accent,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Lệnh Bot phòng thoại',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            '${matchedCmds.length} lệnh',
                            style: TextStyle(fontSize: 14, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: p.border),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: matchedCmds.length,
                        itemBuilder: (ctx, idx) {
                          final item = matchedCmds[idx];
                          return InkWell(
                            onTap: () {
                              if (item.needsArg) {
                                final next = '${item.cmd} ';
                                msgCtrl.text = next;
                                msgCtrl.selection = TextSelection.collapsed(
                                  offset: next.length,
                                );
                              } else {
                                msgCtrl.text = item.cmd;
                                onSend();
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: p.accent.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Text(
                                      item.cmd,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: p.accent,
                                      ),
                                    ),
                                  ),
                                  if (item.args.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      item.args,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      item.desc,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: p.textMuted,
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
              );
            }

            final matches = filter.isEmpty
                ? c.albums
                : c.albums
                      .where((a) => a.name.toLowerCase().contains(filter!))
                      .toList();

            return Container(
              margin: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              decoration: BoxDecoration(
                color: p.dialogSurface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.borderStrong),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                    child: Row(
                      children: [
                        Icon(Icons.album_rounded, size: 14, color: p.accent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Chọn album để phát trong phòng thoại',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${matches.length} album',
                          style: TextStyle(fontSize: 14, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: p.border),
                  if (matches.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Text(
                        c.albums.isEmpty
                            ? 'Chưa có album nào trong thư viện.'
                            : 'Không tìm thấy album phù hợp.',
                        style: TextStyle(fontSize: 15, color: p.textMuted),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: matches.length,
                        itemBuilder: (ctx, idx) {
                          final alb = matches[idx];
                          return InkWell(
                            onTap: () {
                              msgCtrl.clear();
                              unawaited(
                                c.playAlbumInVoiceBot(
                                  alb,
                                  channelId: c.activeChannelId,
                                ),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: p.accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      Icons.library_music_rounded,
                                      size: 14,
                                      color: p.accent,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          alb.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        Text(
                                          '${alb.trackCount} bài',
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: p.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    size: 18,
                                    color: p.accent,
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
            );
          },
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.compact ? 12 : 20,
            8,
            widget.compact ? 12 : 8,
            (widget.compact ? 8 : 0) + MediaQuery.paddingOf(context).bottom,
          ),
          child: _GlassField(
            controller: c,
            palette: p,
            child: Row(
              children: [
                Builder(
                  builder: (btnCtx) => _RoundButton(
                    palette: p,
                    icon: Icons.add_rounded,
                    filled: false,
                    tooltip: 'Đính kèm & Chia sẻ',
                    onTap: () => _showComposerPlusMenu(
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
                            String albumPart = '';
                            for (final t in c.queue) {
                              if (t.id == c.snapshot.trackId &&
                                  t.album.trim().isNotEmpty &&
                                  t.album.toUpperCase() != 'LOCAL') {
                                albumPart = ' · ${t.album.trim()}';
                                break;
                              }
                            }
                            msgCtrl.text =
                                '🎵 Đang nghe: ${c.snapshot.title} — ${c.snapshot.artist}$albumPart';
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
                            final scope = c.activeChannelId ?? 'chat';
                            final cdnUrl = await c.uploadImageToR2(
                              folder: 'chat',
                              scope: scope,
                              filePath: path,
                            );
                            if (cdnUrl != null) {
                              await c.sendSpyJamMessage('', imageUrl: cdnUrl);
                            } else {
                              onUnavailable('Không thể tải ảnh lên Cloud R2.');
                            }
                          }
                        } else if (choice == 'file') {
                          final path = await Win32Bridge.pickAudioFile();
                          if (path != null && path.isNotEmpty) {
                            final nameOnly = path.split(RegExp(r'[/\\]')).last;
                            final scope = c.activeChannelId ?? 'chat';
                            final cdnUrl = await c.uploadFileToR2(
                              scope: scope,
                              filePath: path,
                            );
                            if (cdnUrl != null) {
                              await c.sendSpyJamMessage(
                                '📎 $nameOnly',
                                fileName: nameOnly,
                                fileUrl: cdnUrl,
                              );
                            } else {
                              onUnavailable('Không thể tải tệp lên Cloud R2.');
                            }
                          }
                        }
                      },
                    ),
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
                            scope: c.activeChannelId ?? 'chat',
                            onUploaded: (url) =>
                                c.sendSpyJamMessage('', imageUrl: url),
                          ),
                        );
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      controller: msgCtrl,
                      onSubmitted: (_) => onSend(),
                      style: TextStyle(fontSize: 16, color: p.textPrimary),
                      decoration: _bareInput(
                        p,
                        'Nhắn #$name, hoặc gõ ${c.customBotPrefix} để gọi bot',
                      ),
                    ),
                  ),
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.arrow_forward_rounded,
                  tooltip: 'Gửi tin nhắn',
                  onTap: () => unawaited(onSend()),
                  accent: true,
                ),
                const SizedBox(width: 3),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Lời chào ở đầu kênh, có logo ghép từ hạt.
class _ChannelWelcome extends StatelessWidget {
  const _ChannelWelcome({
    required this.controller,
    required this.palette,
    required this.message,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String message;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 20),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 520;
          final text = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Chào điệp viên mới',
                style: spyDisplayStyle(p, size: wide ? 38 : 26),
              ),
              const SizedBox(height: 4),
              Text(
                message,
                style: TextStyle(fontSize: 16, color: p.textSecondary),
              ),
            ],
          );
          return Row(
            children: [
              SpyGrainLogo(controller: controller, width: wide ? 220 : 110),
              SizedBox(width: wide ? 24 : 12),
              Expanded(child: text),
            ],
          );
        },
      ),
    );
  }
}
