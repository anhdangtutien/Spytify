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
    required this.onReply,
    required this.onCancelReply,
    required this.editing,
    required this.onEdit,
    required this.onCancelEdit,
    required this.onSend,
    required this.onToggleMembers,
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
  final ValueChanged<SpyJamMessageDto> onReply;
  final VoidCallback onCancelReply;

  /// Tin đang được sửa trong ô nhắn.
  final SpyJamMessageDto? editing;
  final ValueChanged<SpyJamMessageDto> onEdit;
  final VoidCallback onCancelEdit;
  final Future<void> Function({String? imageUrl}) onSend;
  final VoidCallback onToggleMembers;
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
  ValueChanged<SpyJamMessageDto> get onReply => widget.onReply;
  VoidCallback get onCancelReply => widget.onCancelReply;
  VoidCallback get onToggleMembers => widget.onToggleMembers;
  ValueChanged<String> get onUnavailable => widget.onUnavailable;

  String get _roomKey =>
      '${widget.controller.activeServerId ?? ''}::${widget.channel?.id ?? ''}';

  int _pick = 0;
  String? _pickedText;
  String? _dismissedText;
  bool _iconPickerOpen = false;
  final _PendingImage _image = _PendingImage();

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
      _iconPickerOpen = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _restoreOrJumpToBottom(forceBottomIfUnseen: true);
        // Đang sửa hay trả lời tin ở kênh cũ thì thôi.
        if (widget.editing != null) widget.onCancelEdit();
        if (widget.replyingTo != null) widget.onCancelReply();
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
    _inputFocus.dispose();
    _image.dispose();
    super.dispose();
  }

  /// Gửi chữ cùng ảnh đang chờ, nếu có.
  Future<void> _submit() async {
    if (_iconPickerOpen) setState(() => _iconPickerOpen = false);
    final path = _image.value;
    if (path == null || widget.editing != null) return widget.onSend();
    if (_image.sending) return;
    final room = _roomKey;
    final url = await _image.upload(
      controller,
      scope: controller.activeChannelId ?? 'chat',
    );
    // Đổi kênh giữa chừng thì giữ ảnh lại, không gửi nhầm kênh.
    if (url == null || !mounted || room != _roomKey) return;
    _image.clear();
    await widget.onSend(imageUrl: url);
  }

  _Suggestions? _suggestionsFor(TextEditingValue value) {
    final text = value.text;
    if (text == _dismissedText) return null;
    if (_mentionSuggestions(value) case final found?) return found;
    if (widget.editing != null) return null;
    final c = widget.controller;
    final raw = text.trimLeft();
    final bot = c.musicBotCalledBy(raw);
    if (bot == null) return null;
    final prefix = raw.startsWith('/') ? '/' : bot.prefix;
    final typed = raw.substring(prefix.length);

    final album = RegExp(
      r'^(?:pa|playalbum)(?:\s+(.*))?$',
      caseSensitive: false,
    ).firstMatch(typed);
    if (album != null) {
      final filter = (album.group(1) ?? '').trim().toLowerCase();
      return (
        title: tr(
          'Chọn album để phát trong phòng thoại',
          'Choose an album to play in the voice room',
        ),
        empty: c.albums.isEmpty
            ? tr(
                'Chưa có album nào trong thư viện.',
                'No albums in your library yet.',
              )
            : tr('Không tìm thấy album phù hợp.', 'No matching albums.'),
        items: [
          for (final item in c.albums)
            if (item.name.toLowerCase().contains(filter))
              (
                label: item.name,
                args: '',
                note: tr('${item.trackCount} bài', '${item.trackCount} songs'),
                command: null,
                needsArg: false,
                album: item,
                member: null,
              ),
        ],
      );
    }

    // Gõ sang phần nội dung thì thôi gợi ý, để Enter gửi lệnh như thường.
    if (typed.contains(RegExp(r'\s'))) return null;
    final query = typed.toLowerCase();
    final items = [
      for (final (name, args, note) in _kBotCommands)
        if (name.startsWith(query))
          (
            label: '$prefix$name',
            args: args,
            note: note,
            command: '$prefix$name',
            needsArg: args.isNotEmpty,
            album: null,
            member: null,
          ),
    ];
    if (items.isEmpty) return null;
    return (
      title: bot.isBase
          ? tr('Lệnh Bot phòng thoại', 'Voice room bot commands')
          : tr('Lệnh của bot ${bot.name}', '${bot.name} commands'),
      empty: '',
      items: items,
    );
  }

  _Suggestions? _mentionSuggestions(TextEditingValue value) {
    final typing = spyMentionBeingTyped(
      value.text,
      value.selection.isCollapsed ? value.selection.baseOffset : -1,
    );
    if (typing == null) return null;
    final c = widget.controller;
    final selfId = c.authSession.userId.trim();
    final items = <_Suggestion>[
      for (final m in spyMentionMatches(
        typing.query,
        c.spyMembers.where((m) => selfId.isEmpty || m.id != selfId),
      ))
        (
          label: m.displayName,
          args: '',
          note: '@${m.username}',
          command: '@${m.username}',
          needsArg: true,
          album: null,
          member: m,
        ),
      if (spyMentionMatchesEveryone(typing.query) &&
          c.canManageServer(c.activeServerId ?? ''))
        (
          label: '@everyone',
          args: '',
          note: tr('Nhắc cả máy chủ', 'Mention the whole server'),
          command: '@everyone',
          needsArg: true,
          album: null,
          member: null,
        ),
    ];
    if (items.isEmpty) return null;
    return (title: tr('Nhắc tên', 'Mention someone'), empty: '', items: items);
  }

  /// Dòng đang chọn; gõ thêm chữ thì quay về dòng đầu.
  int _pickIn(String text, _Suggestions found) => text == _pickedText
      ? _pick.clamp(0, math.max(0, found.items.length - 1))
      : 0;

  void _applySuggestion(_Suggestion item) {
    final input = widget.msgCtrl;
    if (item.album case final album?) {
      final bot = widget.controller.musicBotCalledBy(input.text.trimLeft());
      input.clear();
      unawaited(
        widget.controller.playAlbumInVoiceBot(
          album,
          channelId: widget.controller.activeChannelId,
          bot: bot,
        ),
      );
      return;
    }
    _inputFocus.requestFocus();
    if (item.command!.startsWith('@')) {
      final typing = spyMentionBeingTyped(
        input.text,
        input.selection.baseOffset,
      );
      if (typing == null) return;
      final name = '${item.command} ';
      input.value = TextEditingValue(
        text: input.text.replaceRange(
          typing.start,
          input.selection.baseOffset,
          name,
        ),
        selection: TextSelection.collapsed(offset: typing.start + name.length),
      );
      return;
    }
    final text = item.needsArg ? '${item.command} ' : item.command!;
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    if (!item.needsArg) unawaited(widget.onSend());
  }

  final FocusNode _inputFocus = FocusNode();

  void _edit(SpyJamMessageDto message) {
    widget.onEdit(message);
    _inputFocus.requestFocus();
  }

  bool _handleSuggestionKey(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final text = widget.msgCtrl.text;
    final found = _suggestionsFor(widget.msgCtrl.value);
    final key = event.logicalKey;
    if (found == null) {
      if (key == LogicalKeyboardKey.escape && _iconPickerOpen) {
        setState(() => _iconPickerOpen = false);
        return true;
      }
      if (widget.editing == null || key != LogicalKeyboardKey.escape) {
        return false;
      }
      widget.onCancelEdit();
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      setState(() => _dismissedText = text);
      return true;
    }
    if (found.items.isEmpty) return false;
    final current = _pickIn(text, found);
    final step = switch (key) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step != 0) {
      setState(() {
        _pickedText = text;
        _pick = (current + step) % found.items.length;
      });
      return true;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.tab) {
      if (event is KeyDownEvent) _applySuggestion(found.items[current]);
      return true;
    }
    return false;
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
    final isRoom = channel != null && channel!.kind != 'text';
    final topic = switch (name) {
      'chào-mừng' => tr(
        'Lời cảm ơn chân thành & giới thiệu Cộng đồng Spytify',
        'A big thank-you and an introduction to the Spytify Community',
      ),
      'trò-chuyện-chung' => tr(
        'Giao lưu, báo lỗi và đề xuất tính năng mới',
        'Chat, report bugs and suggest features',
      ),
      'chia-sẻ-nhạc' => tr(
        'Chia sẻ bài hát và album tâm đắc',
        'Share songs and albums you love',
      ),
      'chill-chat' => tr('Trò chuyện chill cùng nhau', 'Hang out and chat'),
      'nhạc-hay' => tr('Chia sẻ những bản nhạc hay', 'Share good music'),
      'Phòng Học Tập & Chill' => tr(
        'Học tập & thư giãn cùng nhau',
        'Study and relax together',
      ),
      'Lounge' => tr('Giao lưu tự do', 'Open chat'),
      _ => tr('Trò chuyện cùng nhau', 'Chat together'),
    };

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
                  label: tr('Mời bạn', 'Invite friends'),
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
                  icon: c.pinnedSpyMessages.isEmpty
                      ? Icons.push_pin_outlined
                      : Icons.push_pin_rounded,
                  tooltip: tr('Tin nhắn đã ghim', 'Pinned messages'),
                  onTap: () => _showPinnedMessagesDialog(context, c, p),
                ),
                const SizedBox(width: 8),
                _RoundButton(
                  palette: p,
                  icon: Icons.people_outline_rounded,
                  tooltip: showMembers
                      ? tr('Ẩn thành viên', 'Hide members')
                      : tr('Hiện thành viên', 'Show members'),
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
                                  tr(
                                    'Đang tải tin nhắn...',
                                    'Loading messages...',
                                  ),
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
                                message: isRoom
                                    ? tr(
                                        'Đây là đoạn chat riêng của phòng $name. Gửi lời chào đầu tiên nhé.',
                                        'This chat belongs to $name only. Say the first hello.',
                                      )
                                    : tr(
                                        'Kênh #$name chưa có tin nhắn nào. Gửi lời chào đầu tiên nhé.',
                                        'No messages in #$name yet. Say the first hello.',
                                      ),
                              ),
                            ),
                    )
                  : ListView.builder(
                      controller: _scrollCtrl,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        widget.compact ? 8 : 12,
                        8,
                        8,
                        12,
                      ),
                      itemCount: c.visibleSpyMessages.length + 1,
                      itemBuilder: (context, idx) {
                        if (idx == 0) {
                          return _ChannelWelcome(
                            controller: c,
                            palette: p,
                            message: isRoom
                                ? tr(
                                    'Đoạn chat riêng của phòng $name.',
                                    'Chat for $name only.',
                                  )
                                : tr(
                                    'Bạn đang ở kênh #$name.',
                                    'You are in #$name.',
                                  ),
                          );
                        }
                        final m = c.visibleSpyMessages[idx - 1];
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
                          compact: widget.compact,
                          onReply: () => onReply(m),
                          onEdit: () => _edit(m),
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
                      tooltip: tr('Nhảy đến hiện tại', 'Jump to latest'),
                      selected: true,
                      onTap: () => _jumpToLatest(animate: true),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (replyingTo != null || widget.editing != null)
          Container(
            margin: const EdgeInsets.fromLTRB(20, 0, 8, 6),
            padding: const EdgeInsets.only(left: 14),
            decoration: BoxDecoration(
              color: p.surfaceElevated,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: [
                Icon(
                  widget.editing != null
                      ? Icons.edit_outlined
                      : Icons.reply_rounded,
                  size: 20,
                  color: p.accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    widget.editing != null
                        ? tr('Đang sửa tin nhắn', 'Editing message')
                        : tr(
                            'Đang trả lời ${replyingTo!.senderName}: ${previewVesperIcons(replyingTo!.body)}',
                            'Replying to ${replyingTo!.senderName}: ${previewVesperIcons(replyingTo!.body)}',
                          ),
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.close_rounded,
                  tooltip: widget.editing != null
                      ? tr('Thôi sửa', 'Cancel edit')
                      : tr('Bỏ trả lời', 'Cancel reply'),
                  onTap: widget.editing != null
                      ? widget.onCancelEdit
                      : onCancelReply,
                  filled: false,
                ),
              ],
            ),
          ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: msgCtrl,
          builder: (context, value, _) {
            final found = _suggestionsFor(value);
            if (found == null) return const SizedBox.shrink();
            // Chạm vào gợi ý thì ô nhắn vẫn giữ bàn phím.
            return TextFieldTapRegion(
              child: _SuggestionList(
                palette: p,
                suggestions: found,
                selected: _pickIn(value.text, found),
                onPick: _applySuggestion,
              ),
            );
          },
        ),
        if (_iconPickerOpen)
          TextFieldTapRegion(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                widget.compact ? 12 : 20,
                8,
                widget.compact ? 12 : 8,
                0,
              ),
              child: Align(
                alignment: widget.compact
                    ? Alignment.center
                    : Alignment.centerRight,
                child: VesperIconPicker(
                  palette: p,
                  isPremium: c.canChangeOutfit,
                  compact: widget.compact,
                  onPick: (icon) {
                    insertVesperIcon(msgCtrl, icon);
                    _inputFocus.requestFocus();
                  },
                ),
              ),
            ),
          ),
        _PendingImageCard(
          image: _image,
          palette: p,
          margin: EdgeInsets.fromLTRB(
            widget.compact ? 12 : 20,
            8,
            widget.compact ? 12 : 8,
            0,
          ),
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
                    tooltip: tr('Đính kèm & Chia sẻ', 'Attach and share'),
                    onTap: () => _showComposerPlusMenu(
                      btnCtx,
                      p,
                      [
                        (
                          value: 'file',
                          label: tr('Tải Lên Tệp', 'Upload file'),
                        ),
                        (
                          value: 'image',
                          label: tr('Tải Lên Ảnh', 'Upload image'),
                        ),
                        (
                          value: 'album',
                          label: tr('Chia sẻ Album', 'Share album'),
                        ),
                        (
                          value: 'track',
                          label: tr(
                            'Đính kèm bài hát bạn đang nghe',
                            'Attach the song you are playing',
                          ),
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
                            msgCtrl.text = tr(
                              '🎵 Đang nghe: ${c.snapshot.title} — ${c.snapshot.artist}$albumPart',
                              '🎵 Now playing: ${c.snapshot.title} — ${c.snapshot.artist}$albumPart',
                            );
                          } else {
                            onUnavailable(
                              tr(
                                'Chưa có bài hát đang phát để đính kèm.',
                                'No song is playing to attach.',
                              ),
                            );
                          }
                        } else if (choice == 'album') {
                          await _showShareAlbumPicker(
                            context,
                            c,
                            p,
                            onPick: (alb) => c.sendSpyJamMessage(
                              tr(
                                'Đã chia sẻ album ${alb.name}',
                                'Shared album ${alb.name}',
                              ),
                              sharedAlbumTitle: alb.name,
                              sharedAlbumCount: alb.trackCount,
                            ),
                          );
                        } else if (choice == 'image') {
                          final path = await Win32Bridge.pickImageFile();
                          if (path != null && path.isNotEmpty) {
                            if (!mounted) return;
                            _image.pick(path);
                            _inputFocus.requestFocus();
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
                              onUnavailable(c.uploadError);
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
                      if (_handleSuggestionKey(event)) {
                        return KeyEventResult.handled;
                      }
                      if (_isPasteKey(event) && widget.editing == null) {
                        unawaited(_image.paste(c));
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      controller: msgCtrl,
                      focusNode: _inputFocus,
                      onSubmitted: (_) => unawaited(_submit()),
                      onTapOutside: (_) =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      style: TextStyle(fontSize: 16, color: p.textPrimary),
                      decoration: _bareInput(
                        p,
                        tr(
                          'Nhắn #$name, hoặc gõ ${c.customBotPrefix} để gọi bot',
                          'Message #$name, or type ${c.customBotPrefix} to call the bot',
                        ),
                      ),
                    ),
                  ),
                ),
                _RoundButton(
                  palette: p,
                  icon: Icons.sentiment_satisfied_alt_rounded,
                  tooltip: tr('Icon Vesper', 'Vesper icons'),
                  selected: _iconPickerOpen,
                  filled: _iconPickerOpen,
                  onTap: () =>
                      setState(() => _iconPickerOpen = !_iconPickerOpen),
                ),
                const SizedBox(width: 4),
                _RoundButton(
                  palette: p,
                  icon: Icons.arrow_forward_rounded,
                  tooltip: tr('Gửi tin nhắn', 'Send message'),
                  onTap: () => unawaited(_submit()),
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
                tr('Chào điệp viên mới', 'Welcome, new agent'),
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

List<(String, String, String)> get _kBotCommands => [
  (
    'p',
    tr('<tên bài / link YouTube>', '<song name / YouTube link>'),
    tr('Phát bài hát trong phòng thoại', 'Play a song in the voice room'),
  ),
  (
    'play',
    tr('<tên bài / link YouTube>', '<song name / YouTube link>'),
    tr(
      'Phát nhạc trên YouTube trong phòng thoại',
      'Play from YouTube in the voice room',
    ),
  ),
  (
    'pa',
    tr('<tên album>', '<album name>'),
    tr(
      'Mở danh sách và phát album của bạn',
      'Open the list and play one of your albums',
    ),
  ),
  (
    'playalbum',
    tr('<tên album>', '<album name>'),
    tr(
      'Phát toàn bộ album trong phòng thoại',
      'Play a whole album in the voice room',
    ),
  ),
  (
    'skip',
    '',
    tr(
      'Chuyển sang bài tiếp theo trong hàng đợi',
      'Skip to the next song in the queue',
    ),
  ),
  (
    'queue',
    '',
    tr('Xem danh sách bài sắp phát của bot', 'See what the bot plays next'),
  ),
  ('np', '', tr('Xem bài hát bot đang phát', 'See what the bot is playing')),
  ('pause', '', tr('Tạm dừng nhạc bot', 'Pause the bot')),
  ('resume', '', tr('Tiếp tục phát nhạc bot', 'Resume the bot')),
  ('stop', '', tr('Dừng phát nhạc bot', 'Stop the bot')),
  (
    'share',
    '',
    tr(
      'Bật/tắt Bot chia sẻ màn hình luồng live',
      "Turn the bot's live screen share on or off",
    ),
  ),
];

typedef _Suggestion = ({
  String label,
  String args,
  String note,
  String? command,
  bool needsArg,
  AlbumSummary? album,
  SpyJamMember? member,
});

typedef _Suggestions = ({String title, String empty, List<_Suggestion> items});

/// Gợi ý lệnh bot, album và người để nhắc tên phía trên ô nhắn tin, chọn bằng chuột hoặc bằng
/// phím mũi tên, Enter và Tab.
class _SuggestionList extends StatefulWidget {
  const _SuggestionList({
    required this.palette,
    required this.suggestions,
    required this.selected,
    required this.onPick,
  });

  final SpyPalette palette;
  final _Suggestions suggestions;
  final int selected;
  final ValueChanged<_Suggestion> onPick;

  @override
  State<_SuggestionList> createState() => _SuggestionListState();
}

class _SuggestionListState extends State<_SuggestionList> {
  double get _rowHeight =>
      widget.suggestions.items.any((item) => item.album != null) ? 58 : 46;
  final ScrollController _scroll = ScrollController();

  @override
  void didUpdateWidget(_SuggestionList old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showSelected());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showSelected() {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    final top = widget.selected * _rowHeight;
    final lowest = top + _rowHeight - position.viewportDimension;
    if (position.pixels > top) {
      _scroll.jumpTo(top);
    } else if (position.pixels < lowest) {
      _scroll.jumpTo(math.min(lowest, position.maxScrollExtent));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final items = widget.suggestions.items;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 8, 0),
      decoration: BoxDecoration(
        color: p.dialogSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.borderStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.suggestions.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  // Điện thoại chọn bằng cách chạm nên không cần chỉ phím.
                  if (MediaQuery.sizeOf(context).width >= 700)
                    Text(
                      tr(
                        '↑ ↓ để chọn, Enter để dùng',
                        '↑ ↓ to choose, Enter to use',
                      ),
                      style: TextStyle(fontSize: 14, color: p.textMuted),
                    ),
                ],
              ),
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Text(
                  widget.suggestions.empty,
                  style: TextStyle(fontSize: 15, color: p.textMuted),
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: _rowHeight * 5),
                child: ListView.builder(
                  controller: _scroll,
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemExtent: _rowHeight,
                  itemCount: items.length,
                  itemBuilder: (context, index) => _buildRow(
                    items[index],
                    selected: index == widget.selected,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(_Suggestion item, {required bool selected}) {
    final p = widget.palette;
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: () => widget.onPick(item),
        child: ColoredBox(
          color: selected
              ? p.textPrimary.withValues(alpha: 0.12)
              : Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: switch (item) {
              _ when item.album != null => _buildAlbum(item, item.album!),
              _ when item.member != null => _buildMember(item, item.member!),
              _ => _buildCommand(item),
            },
          ),
        ),
      ),
    );
  }

  Widget _buildCommand(_Suggestion item) {
    final p = widget.palette;
    return Row(
      children: [
        Text(
          item.label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: p.accent,
          ),
        ),
        if (item.args.isNotEmpty) ...[
          const SizedBox(width: 8),
          Text(
            item.args,
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        ],
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            item.note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        ),
      ],
    );
  }

  Widget _buildMember(_Suggestion item, SpyJamMember member) {
    final p = widget.palette;
    return Row(
      children: [
        _SpyAvatar(
          palette: p,
          name: member.displayName,
          url: member.avatarUrl,
          size: 30,
          dimmed: !member.isOnline,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            item.note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        ),
      ],
    );
  }

  Widget _buildAlbum(_Suggestion item, AlbumSummary album) {
    final p = widget.palette;
    return Row(
      children: [
        SizedBox.square(
          dimension: 42,
          child: SpyArt(
            palette: p,
            url: album.coverArt,
            label: album.name,
            radius: 10,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(item.note, style: TextStyle(fontSize: 14, color: p.textSecondary)),
      ],
    );
  }
}
