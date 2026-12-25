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
  final Future<void> Function() onSend;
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
  Future<void> Function() get onSend => widget.onSend;
  VoidCallback get onToggleMembers => widget.onToggleMembers;
  ValueChanged<String> get onUnavailable => widget.onUnavailable;

  String get _roomKey =>
      '${widget.controller.activeServerId ?? ''}::${widget.channel?.id ?? ''}';

  int _pick = 0;
  String? _pickedText;
  String? _dismissedText;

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

  _Suggestions? _suggestionsFor(String text) {
    if (text == _dismissedText) return null;
    final c = widget.controller;
    final raw = text.trimLeft();
    final prefix = [
      c.customBotPrefix,
      '/',
    ].where((item) => item.isNotEmpty && raw.startsWith(item)).firstOrNull;
    if (prefix == null) return null;
    final typed = raw.substring(prefix.length);

    final album = RegExp(
      r'^(?:pa|playalbum)(?:\s+(.*))?$',
      caseSensitive: false,
    ).firstMatch(typed);
    if (album != null) {
      final filter = (album.group(1) ?? '').trim().toLowerCase();
      return (
        title: 'Chọn album để phát trong phòng thoại',
        empty: c.albums.isEmpty
            ? 'Chưa có album nào trong thư viện.'
            : 'Không tìm thấy album phù hợp.',
        items: [
          for (final item in c.albums)
            if (item.name.toLowerCase().contains(filter))
              (
                label: item.name,
                args: '',
                note: '${item.trackCount} bài',
                command: null,
                needsArg: false,
                album: item,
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
          ),
    ];
    if (items.isEmpty) return null;
    return (title: 'Lệnh Bot phòng thoại', empty: '', items: items);
  }

  /// Dòng đang chọn; gõ thêm chữ thì quay về dòng đầu.
  int _pickIn(String text, _Suggestions found) => text == _pickedText
      ? _pick.clamp(0, math.max(0, found.items.length - 1))
      : 0;

  void _applySuggestion(_Suggestion item) {
    final input = widget.msgCtrl;
    if (item.album case final album?) {
      input.clear();
      unawaited(
        widget.controller.playAlbumInVoiceBot(
          album,
          channelId: widget.controller.activeChannelId,
        ),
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

  bool _handleSuggestionKey(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final text = widget.msgCtrl.text;
    final found = _suggestionsFor(text);
    if (found == null) return false;
    final key = event.logicalKey;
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
            final found = _suggestionsFor(value.text);
            if (found == null) return const SizedBox.shrink();
            return _SuggestionList(
              palette: p,
              suggestions: found,
              selected: _pickIn(value.text, found),
              onPick: _applySuggestion,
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
                      if (_handleSuggestionKey(event)) {
                        return KeyEventResult.handled;
                      }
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

const List<(String, String, String)> _kBotCommands = [
  ('p', '<tên bài / link YouTube>', 'Phát bài hát trong phòng thoại'),
  (
    'play',
    '<tên bài / link YouTube>',
    'Phát nhạc trên YouTube trong phòng thoại',
  ),
  ('pa', '<tên album>', 'Mở danh sách và phát album của bạn'),
  ('playalbum', '<tên album>', 'Phát toàn bộ album trong phòng thoại'),
  ('skip', '', 'Chuyển sang bài tiếp theo trong hàng đợi'),
  ('queue', '', 'Xem danh sách bài sắp phát của bot'),
  ('np', '', 'Xem bài hát bot đang phát'),
  ('pause', '', 'Tạm dừng nhạc bot'),
  ('resume', '', 'Tiếp tục phát nhạc bot'),
  ('stop', '', 'Dừng phát nhạc bot'),
  ('share', '', 'Bật/tắt Bot chia sẻ màn hình luồng live'),
];

typedef _Suggestion = ({
  String label,
  String args,
  String note,
  String? command,
  bool needsArg,
  AlbumSummary? album,
});

typedef _Suggestions = ({String title, String empty, List<_Suggestion> items});

/// Gợi ý lệnh bot và album phía trên ô nhắn tin, chọn bằng chuột hoặc bằng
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
  static const double _rowHeight = 46;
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
                  Text(
                    '↑ ↓ để chọn, Enter để dùng',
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
                constraints: const BoxConstraints(maxHeight: _rowHeight * 5),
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
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: item.album == null ? p.accent : p.textPrimary,
                    ),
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
            ),
          ),
        ),
      ),
    );
  }
}
