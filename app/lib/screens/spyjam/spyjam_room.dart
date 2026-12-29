part of '../spyjam_screen.dart';

enum _RoomTab { chat, queue, lyrics }

/// Phòng nghe: bìa hạt và người trong phòng ở giữa, trò chuyện, hàng chờ và lời
/// ở bảng bên phải, mọi nút điều khiển nằm trên thanh kính dưới cùng.
class _ListeningRoom extends StatefulWidget {
  const _ListeningRoom({
    required this.controller,
    required this.palette,
    required this.serverName,
    required this.compact,
    required this.chat,
    required this.watchPartyOpen,
    required this.screenSharing,
    required this.deafened,
    required this.cameraOn,
    required this.onToggleWatchParty,
    required this.onToggleScreenShare,
    required this.onToggleDeafen,
    required this.onToggleCamera,
    required this.onMinimize,
    required this.onLeave,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String serverName;
  final bool compact;

  /// Đoạn chat riêng của phòng này.
  final Widget chat;
  final bool watchPartyOpen;
  final bool screenSharing;
  final bool deafened;
  final bool cameraOn;
  final VoidCallback onToggleWatchParty;
  final VoidCallback onToggleScreenShare;
  final VoidCallback onToggleDeafen;
  final VoidCallback onToggleCamera;
  final VoidCallback onMinimize;
  final VoidCallback onLeave;

  @override
  State<_ListeningRoom> createState() => _ListeningRoomState();
}

class _ListeningRoomState extends State<_ListeningRoom> {
  _RoomTab _tab = _RoomTab.chat;
  final GlobalKey _panelKey = GlobalKey();

  FerrumController get c => widget.controller;
  SpyPalette get p => widget.palette;

  void _selectTab(_RoomTab tab) {
    setState(() => _tab = tab);
    if (tab == _RoomTab.queue) unawaited(c.loadQueue());
  }

  void _invite() => showSpyJamInviteDialog(
    context,
    c,
    p,
    isVoice: true,
    channelName: c.voiceRoomName,
  );

  void _findMusic() => c.setSection(NavSection.search);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: c.voiceRoom,
      builder: (context, _, _) =>
          widget.compact ? _buildCompact(context) : _buildWide(),
    );
  }

  Widget _buildWide() {
    return LayoutBuilder(
      builder: (context, box) {
        final panelWidth = box.maxWidth >= 1080 ? 372.0 : 324.0;
        final stage = _buildStage();
        // Cửa sổ thấp thì dành hết chỗ cho hình đang xem.
        // Xem chung thì người trong phòng nằm cạnh khung chat.
        final showPeople =
            !widget.watchPartyOpen && (stage == null || box.maxHeight >= 680);
        return Column(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _buildHeader(),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 16, 28, 16),
                            child:
                                stage ??
                                _RoomHero(
                                  controller: c,
                                  palette: p,
                                  onFindMusic: _findMusic,
                                ),
                          ),
                        ),
                        if (showPeople) ...[
                          _buildPeople(avatarSize: 72),
                          const SizedBox(height: 16),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: panelWidth, child: _buildPanel()),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _buildControls(),
          ],
        );
      },
    );
  }

  Widget _buildCompact(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        MediaQuery.paddingOf(context).bottom,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          // Khi bàn phím mở thì chỉ ẩn phần trên/dưới bằng Offstage để không
          // hủy và dựng lại _ChatPane (tránh mất focus làm bàn phím nhảy đóng).
          final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
          final roomy = !typing && box.maxHeight >= 520;
          final stage = _buildStage();
          return Column(
            children: [
              _buildHeader(),
              Offstage(
                offstage: !roomy,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 12),
                    if (stage != null)
                      SizedBox(
                        height: widget.watchPartyOpen
                            ? box.maxWidth * 9 / 16 + 116
                            : box.maxWidth * 9 / 16,
                        child: stage,
                      )
                    else ...[
                      _RoomHero(
                        controller: c,
                        palette: p,
                        compact: true,
                        onFindMusic: _findMusic,
                      ),
                      const SizedBox(height: 14),
                      _buildPeople(avatarSize: 50),
                    ],
                    const SizedBox(height: 12),
                  ],
                ),
              ),
              Expanded(
                child: KeyedSubtree(key: _panelKey, child: _buildPanel()),
              ),
              Offstage(
                offstage: !roomy,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [const SizedBox(height: 10), _buildControls()],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Hình đang được chia sẻ; null thì phòng hiện bìa bài đang phát.
  Widget? _buildStage() {
    if (widget.watchPartyOpen) {
      return _WatchPartyPlayerCard(
        controller: c,
        palette: p,
        onClose: widget.onToggleWatchParty,
      );
    }
    final room = c.voiceRoom.value;
    // Chưa vào được phòng thì cho mở lại tab trình duyệt.
    final needsTab =
        voiceRunsInBrowser && c.rustReady && c.inVoiceCall && !room.connected;
    if (room.videoCount > 0 || needsTab) return const VoiceRoomStage();
    if (c.isRadioBotActive && c.radioBotScreenSharing) {
      return _BotLiveScreenShareView(
        controller: c,
        palette: p,
        onStopShare: c.stopRadioBotScreenShare,
      );
    }
    return null;
  }

  Widget _buildHeader() {
    return Row(
      children: [
        _RoundButton(
          palette: p,
          icon: Icons.chevron_left_rounded,
          tooltip: tr('Thu nhỏ về kênh chat', 'Back to the chat channel'),
          onTap: widget.onMinimize,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.voiceRoomName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: spyDisplayStyle(p, size: widget.compact ? 26 : 34),
              ),
              Text(
                tr(
                  'Phòng thoại chung của ${widget.serverName}',
                  'Voice room in ${widget.serverName}',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, color: p.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (widget.compact)
          _RoundButton(
            palette: p,
            icon: Icons.add_rounded,
            tooltip: tr('Mời vào phòng thoại', 'Invite to voice room'),
            onTap: _invite,
          )
        else
          Padding(
            padding: const EdgeInsets.only(right: 28),
            child: Tooltip(
              message: tr('Mời vào phòng thoại', 'Invite to voice room'),
              child: SpyPillButton(
                palette: p,
                label: tr('Mời bạn', 'Invite friends'),
                icon: Icons.add_rounded,
                height: 44,
                onTap: _invite,
              ),
            ),
          ),
      ],
    );
  }

  /// Những người khác đang ở trong phòng, mỗi người một lần.
  List<VoicePerson> _peopleHere() {
    final room = c.voiceRoom.value;
    final selfId = c.effectivePresenceUserId;
    final seenPeerIds = <String>{if (selfId.isNotEmpty) selfId};
    final mergedPeople = <VoicePerson>[];
    if (room.connected) {
      for (final person in room.people) {
        if (person.id.isNotEmpty && seenPeerIds.add(person.id)) {
          mergedPeople.add(person);
        }
      }
    } else {
      // Khi LiveKit chưa nối (ví dụ trên điện thoại lúc tab trình duyệt đang mở/nối lại),
      // hiển thị người trong phòng từ Realtime Presence để điện thoại và PC thấy nhau ngay.
      for (final peer in c.currentVoicePresencePeers) {
        if (peer.id.isNotEmpty && seenPeerIds.add(peer.id)) {
          mergedPeople.add(
            VoicePerson(
              id: peer.id,
              name: peer.name,
              micOn: true,
              speaking: false,
            ),
          );
        }
      }
    }
    return mergedPeople;
  }

  String? _avatarOf(String id) {
    final pool = c.spyAllMembers.isNotEmpty ? c.spyAllMembers : c.spyMembers;
    return pool.where((m) => m.id == id).firstOrNull?.avatarUrl ??
        c.peerPresenceFor(id)?.avatarUrl;
  }

  Widget _micWarning() => Semantics(
    liveRegion: true,
    child: Text(
      tr(
        'Không mở được micro nên chưa ai nghe thấy bạn. Kiểm tra quyền dùng micro và app khác đang giữ micro, rồi bật lại.',
        "Your microphone didn't open, so nobody can hear you. Check its permission and whether another app is using it, then unmute.",
      ),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 14, height: 1.4, color: p.danger),
    ),
  );

  /// Hàng người gọn cạnh khung chat khi đang xem chung.
  Widget _buildPeopleStrip() {
    final account = c.authSession;
    final own = account.authenticated ? account.displayName.trim() : '';
    final people = _peopleHere();
    Widget face(String name, String? url, bool speaking) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tooltip(
        message: name,
        child: _SpyAvatar(
          palette: p,
          name: name,
          url: url,
          size: 40,
          ringColor: speaking ? p.accent : null,
        ),
      ),
    );
    return Padding(
      key: const ValueKey('spyjam-watch-people'),
      padding: const EdgeInsets.fromLTRB(8, 0, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  face(
                    own.isEmpty ? tr('Khách', 'Guest') : own,
                    c.profileAvatarPath,
                    c.voiceRoom.value.selfSpeaking,
                  ),
                  for (final person in people)
                    GestureDetector(
                      onSecondaryTapDown: (d) =>
                          _showPersonMenu(d.globalPosition, person),
                      onLongPressStart: (d) =>
                          _showPersonMenu(d.globalPosition, person),
                      child: face(
                        person.name,
                        _avatarOf(person.id),
                        person.speaking,
                      ),
                    ),
                ],
              ),
            ),
          ),
          _RoundButton(
            palette: p,
            icon: Icons.person_add_alt_1_rounded,
            tooltip: tr('Mời vào phòng thoại', 'Invite to voice room'),
            onTap: _invite,
          ),
        ],
      ),
    );
  }

  Widget _buildPeople({required double avatarSize}) {
    final account = c.authSession;
    final accountName = account.authenticated ? account.displayName.trim() : '';
    final room = c.voiceRoom.value;
    final botName = c.activeRadioBotName ?? 'DJ Bot';
    final gap = SizedBox(width: widget.compact ? 8 : 24);
    final mergedPeople = _peopleHere();
    final row = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RoomPerson(
            palette: p,
            avatarSize: avatarSize,
            name: accountName.isEmpty ? tr('Khách', 'Guest') : accountName,
            url: c.profileAvatarPath,
            status: c.rustReady && !room.connected
                ? tr('Chưa kết nối', 'Not connected')
                : widget.deafened
                ? tr('Đã tắt loa', 'Deafened')
                : c.micMuted
                ? tr('Đã tắt mic', 'Mic muted')
                : room.selfSpeaking
                ? tr('Đang nói', 'Speaking')
                : tr('Đang mở mic', 'Mic on'),
            ringed: room.selfSpeaking,
          ),
          for (final person in mergedPeople) ...[
            gap,
            GestureDetector(
              onSecondaryTapDown: (d) =>
                  _showPersonMenu(d.globalPosition, person),
              onLongPressStart: (d) =>
                  _showPersonMenu(d.globalPosition, person),
              child: _RoomPerson(
                palette: p,
                avatarSize: avatarSize,
                name: person.name,
                url: _avatarOf(person.id),
                status: c.isPeerMuted(person.id)
                    ? tr('Bạn đã tắt tiếng', 'You muted this')
                    : !person.micOn
                    ? tr('Đã tắt mic', 'Mic muted')
                    : person.speaking
                    ? tr('Đang nói', 'Speaking')
                    : tr('Đang mở mic', 'Mic on'),
                ringed: person.speaking,
              ),
            ),
          ],
          if (c.isRadioBotActive) ...[
            gap,
            GestureDetector(
              onSecondaryTapDown: (d) =>
                  _showBotMenu(d.globalPosition, botName),
              onLongPressStart: (d) => _showBotMenu(d.globalPosition, botName),
              child: _RoomPerson(
                palette: p,
                avatarSize: avatarSize,
                name: botName,
                url: c.activeRadioBotAvatar,
                icon: Icons.graphic_eq_rounded,
                status: c.radioBotMuted
                    ? tr('Bạn đã tắt tiếng', 'Muted for you')
                    : c.radioBotPaused
                    ? tr('Đang tạm dừng', 'Paused')
                    : tr('Bot nhạc', 'Music bot'),
                ringed: !c.radioBotMuted && !c.radioBotPaused,
              ),
            ),
          ],
        ],
      ),
    );
    final people = Align(
      alignment: widget.compact ? Alignment.centerLeft : Alignment.center,
      heightFactor: 1,
      child: row,
    );
    if (!c.micFailed) return people;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [people, const SizedBox(height: 8), _micWarning()],
    );
  }

  void _showPersonMenu(Offset position, VoicePerson person) {
    _showDiscordEntityContextMenu(
      context,
      globalPosition: position,
      controller: c,
      palette: p,
      id: person.id,
      displayName: person.name,
      inVoice: true,
    );
  }

  void _showBotMenu(Offset position, String botName) {
    _showDiscordEntityContextMenu(
      context,
      globalPosition: position,
      controller: c,
      palette: p,
      id: c.activeRadioChannelId ?? 'bot_radio',
      displayName: botName,
      isBot: true,
      inVoice: true,
      isStationBot: c.activeRadioIsStation,
    );
  }

  Widget _buildPanel() {
    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      radius: 32,
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          _RoomTabs(palette: p, selected: _tab, onSelect: _selectTab),
          const SizedBox(height: 8),
          if (widget.watchPartyOpen) ...[
            _buildPeopleStrip(),
            if (c.micFailed) _micWarning(),
          ],
          Expanded(
            child: switch (_tab) {
              _RoomTab.chat => MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: widget.chat,
              ),
              _RoomTab.queue => _RoomQueue(
                controller: c,
                palette: p,
                onFindMusic: _findMusic,
              ),
              _RoomTab.lyrics => _RoomLyrics(controller: c, palette: p),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildControls() {
    return _RoomControls(
      controller: c,
      palette: p,
      compact: widget.compact,
      watchPartyOpen: widget.watchPartyOpen,
      screenSharing: widget.screenSharing,
      deafened: widget.deafened,
      cameraOn: widget.cameraOn,
      onToggleWatchParty: widget.onToggleWatchParty,
      onToggleScreenShare: widget.onToggleScreenShare,
      onToggleDeafen: widget.onToggleDeafen,
      onToggleCamera: widget.onToggleCamera,
      onLeave: widget.onLeave,
    );
  }
}

/// Bìa hạt cùng tên bài. Khi bot đang phát thì hiện nhạc của bot.
class _RoomHero extends StatelessWidget {
  const _RoomHero({
    required this.controller,
    required this.palette,
    required this.onFindMusic,
    this.compact = false,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final VoidCallback onFindMusic;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final snap = c.snapshot;
    final bot = c.isRadioBotActive;
    final playing = bot || snap.hasTrack;
    final (title, artist, note) = bot
        ? (
            c.activeRadioStreamTitle ?? 'Radio 24/7',
            c.activeRadioBotName ?? 'DJ Bot',
            tr('Bot đang phát trong phòng', 'The bot is playing in this room'),
          )
        : snap.hasTrack
        ? (
            snap.title,
            snap.artist,
            tr('Đang phát trên máy của bạn', 'Playing on this device'),
          )
        : (
            tr('Chưa có nhạc', 'No music'),
            tr(
              'Chọn một bài, hoặc gõ ${c.customBotPrefix}p và tên bài trong trò chuyện để gọi bot.',
              'Pick a song, or type ${c.customBotPrefix}p and a song name in chat to call the bot.',
            ),
            null,
          );

    return LayoutBuilder(
      builder: (context, box) {
        final coverSize = compact
            ? 148.0
            : math
                  .min(box.maxWidth * 0.46, box.maxHeight)
                  .clamp(120.0, 400.0)
                  .toDouble();
        final titleSize = compact
            ? 28.0
            : (box.maxWidth * 0.072).clamp(30.0, 60.0).toDouble();
        final cover = SpyGrainCover(
          controller: c,
          url: bot ? null : snap.coverArt,
          assetPath: bot || !snap.hasTrack ? null : refArtFor(snap.title),
          size: coverSize,
        );
        return Row(
          children: [
            cover,
            SizedBox(width: compact ? 16 : 36),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: spyDisplayStyle(p, size: titleSize),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    artist,
                    maxLines: playing ? 1 : 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact || !playing ? 16 : 20,
                      height: 1.4,
                      fontWeight: playing ? FontWeight.w500 : FontWeight.w400,
                      color: playing ? p.textPrimary : p.textSecondary,
                    ),
                  ),
                  if (note != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      note,
                      style: TextStyle(fontSize: 15, color: p.textSecondary),
                    ),
                  ],
                  if (!playing) ...[
                    const SizedBox(height: 14),
                    SpyPillButton(
                      palette: p,
                      label: tr('Tìm nhạc', 'Find music'),
                      icon: Icons.search_rounded,
                      primary: true,
                      height: 44,
                      onTap: onFindMusic,
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RoomPerson extends StatelessWidget {
  const _RoomPerson({
    required this.palette,
    required this.avatarSize,
    required this.name,
    required this.url,
    required this.status,
    required this.ringed,
    this.icon,
  });

  final SpyPalette palette;
  final double avatarSize;
  final String name;
  final String? url;
  final String status;

  /// Vòng màu nhấn: người đang nói hoặc bot đang có tiếng.
  final bool ringed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return SizedBox(
      width: math.max(96, avatarSize + 48),
      child: Column(
        children: [
          _SpyAvatar(
            palette: p,
            name: name,
            url: url,
            icon: icon,
            size: avatarSize,
            ringColor: ringed ? p.accent : null,
          ),
          const SizedBox(height: 8),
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
            status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _RoomTabs extends StatelessWidget {
  const _RoomTabs({
    required this.palette,
    required this.selected,
    required this.onSelect,
  });

  final SpyPalette palette;
  final _RoomTab selected;
  final ValueChanged<_RoomTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Material(
      color: p.surfaceElevated,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          children: [
            for (final (tab, label) in [
              (_RoomTab.chat, tr('Trò chuyện', 'Chat')),
              (_RoomTab.queue, tr('Hàng chờ', 'Queue')),
              (_RoomTab.lyrics, tr('Lời', 'Lyrics')),
            ])
              Expanded(
                child: Semantics(
                  button: true,
                  selected: tab == selected,
                  child: Material(
                    color: tab == selected ? p.textPrimary : Colors.transparent,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onSelect(tab),
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: Text(
                            label,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: tab == selected ? p.canvas : p.textPrimary,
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
    );
  }
}

/// Các bài sắp phát, của bot nếu bot đang phát, còn lại là hàng chờ của bạn.
class _RoomQueue extends StatelessWidget {
  const _RoomQueue({
    required this.controller,
    required this.palette,
    required this.onFindMusic,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final VoidCallback onFindMusic;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final bot = c.isRadioBotActive;
    final botPrefix = c.musicBotsOf(c.activeServerId).first.prefix;
    final tracks = bot ? c.radioBotQueue : c.queue;
    final current = bot
        ? c.radioBotQueueIndex
        : (c.snapshot.hasTrack ? c.snapshot.queueIndex : -1);
    final first = math.max(0, current + 1);
    final count = math.max(0, tracks.length - first);
    return Column(
      children: [
        Expanded(
          child: count == 0
              ? _RoomNotice(
                  palette: p,
                  title: tr('Chưa có bài nào chờ', 'Nothing in the queue'),
                  message: bot
                      ? tr(
                          'Gõ ${botPrefix}pa và tên album để bot phát cả album.',
                          'Type ${botPrefix}pa and an album name to play a whole album.',
                        )
                      : tr(
                          'Thêm bài từ Tìm kiếm hoặc Kho nhạc để nghe tiếp.',
                          'Add songs from Search or Library to keep listening.',
                        ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: count,
                  itemBuilder: (context, i) {
                    final index = first + i;
                    return _RoomQueueRow(
                      palette: p,
                      track: tracks[index],
                      // Bot chỉ hỗ trợ chuyển lần lượt, không chọn bài bất kỳ.
                      onPlay: bot ? null : () => c.playQueueIndex(index),
                      onRemove: bot ? null : () => c.removeFromQueue(index),
                    );
                  },
                ),
        ),
        if (!bot) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SpyPillButton(
              palette: p,
              label: tr('Thêm bài', 'Add songs'),
              icon: Icons.add_rounded,
              onTap: onFindMusic,
            ),
          ),
        ],
      ],
    );
  }
}

class _RoomQueueRow extends StatelessWidget {
  const _RoomQueueRow({
    required this.palette,
    required this.track,
    required this.onPlay,
    required this.onRemove,
  });

  final SpyPalette palette;
  final TrackItem track;
  final VoidCallback? onPlay;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final seconds = track.durationSecs.toInt();
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onPlay,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 48,
                child: SpyArt(
                  palette: p,
                  url: track.coverArt,
                  label: track.title,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      seconds > 0
                          ? '${track.artist}, ${formatTrackDuration(seconds)}'
                          : track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              if (onRemove != null)
                _RoundButton(
                  palette: p,
                  icon: Icons.close_rounded,
                  tooltip: tr('Bỏ khỏi hàng chờ', 'Remove from queue'),
                  filled: false,
                  onTap: onRemove,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lời bài đang phát, tự cuộn tới câu đang hát.
class _RoomLyrics extends StatefulWidget {
  const _RoomLyrics({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_RoomLyrics> createState() => _RoomLyricsState();
}

class _RoomLyricsState extends State<_RoomLyrics> {
  final GlobalKey _activeKey = GlobalKey();
  String? _requestedTrack;
  int _shownLine = -1;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_loadIfNeeded);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadIfNeeded());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_loadIfNeeded);
    super.dispose();
  }

  void _loadIfNeeded() {
    final c = widget.controller;
    final snap = c.snapshot;
    if (!mounted || !snap.hasTrack || snap.trackId == _requestedTrack) return;
    _requestedTrack = snap.trackId;
    _shownLine = -1;
    // Bộ điều khiển xóa lời cũ mỗi khi đổi bài, nên còn lời là đúng bài này.
    if (c.currentLyrics == null && !c.lyricsLoading) {
      unawaited(c.loadLyricsForCurrentTrack());
    }
  }

  void _followLine(int line) {
    if (line == _shownLine) return;
    _shownLine = line;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _activeKey.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.4,
        duration: MediaQuery.disableAnimationsOf(target)
            ? Duration.zero
            : const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    if (c.isRadioBotActive) {
      return _RoomNotice(
        palette: p,
        title: tr('Nhạc của bot chưa có lời', 'No lyrics for bot music yet'),
        message: tr(
          'Lời chỉ hiện với bài bạn đang phát trên máy này.',
          'Lyrics only show for songs playing on this device.',
        ),
      );
    }
    if (!c.snapshot.hasTrack) {
      return _RoomNotice(
        palette: p,
        title: tr('Chưa có nhạc', 'No music'),
        message: tr(
          'Phát một bài để xem lời ở đây.',
          'Play a song to see its lyrics here.',
        ),
      );
    }
    if (c.lyricsLoading) {
      return Center(child: CircularProgressIndicator(color: p.accent));
    }
    final lyrics = c.currentLyrics;
    if (lyrics == null || (lyrics.lines.isEmpty && lyrics.plainText.isEmpty)) {
      return _RoomNotice(
        palette: p,
        title: tr('Chưa tìm thấy lời', 'No lyrics found'),
        message: tr(
          'Bài này chưa có lời trong kho lời mở LRCLIB.',
          'LRCLIB, the open lyrics library, has no lyrics for this song.',
        ),
      );
    }
    if (!lyrics.synced || lyrics.lines.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        child: Text(
          lyrics.plainText,
          style: TextStyle(fontSize: 17, height: 1.8, color: p.textPrimary),
        ),
      );
    }
    final position = c.snapshot.positionSec + 0.35;
    final active = lyrics.lines.lastIndexWhere((l) => l.timeSecs <= position);
    _followLine(active);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, line) in lyrics.lines.indexed)
            InkWell(
              key: i == active ? _activeKey : null,
              onTap: () => c.seekTo(line.timeSecs.floor()),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                child: Text(
                  line.text,
                  style: TextStyle(
                    fontSize: i == active ? 24 : 18,
                    height: 1.3,
                    fontWeight: i == active ? FontWeight.w700 : FontWeight.w500,
                    color: i == active ? p.textPrimary : p.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RoomNotice extends StatelessWidget {
  const _RoomNotice({
    required this.palette,
    required this.title,
    required this.message,
  });

  final SpyPalette palette;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _RoomAction { next, deafen, share, botShare, settings }

/// Thanh điều khiển của phòng: phát nhạc bên trái, thoại và hình bên phải.
class _RoomControls extends StatelessWidget {
  const _RoomControls({
    required this.controller,
    required this.palette,
    required this.compact,
    required this.watchPartyOpen,
    required this.screenSharing,
    required this.deafened,
    required this.cameraOn,
    required this.onToggleWatchParty,
    required this.onToggleScreenShare,
    required this.onToggleDeafen,
    required this.onToggleCamera,
    required this.onLeave,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final bool compact;
  final bool watchPartyOpen;
  final bool screenSharing;
  final bool deafened;
  final bool cameraOn;
  final VoidCallback onToggleWatchParty;
  final VoidCallback onToggleScreenShare;
  final VoidCallback onToggleDeafen;
  final VoidCallback onToggleCamera;
  final VoidCallback onLeave;

  VoidCallback? get _next {
    final c = controller;
    if (c.isRadioBotActive) {
      return c.radioBotQueueIndex + 1 < c.radioBotQueue.length
          ? c.skipRadioBotTrack
          : null;
    }
    return c.snapshot.queueLen > 1 ? c.nextTrack : null;
  }

  Future<void> _openMore(BuildContext anchor, BuildContext context) async {
    final c = controller;
    final action = await showSpyAnchoredPopover<_RoomAction>(
      anchorContext: anchor,
      palette: palette,
      openUpward: true,
      alignRight: true,
      items: [
        if (_next != null)
          SpyPopoverItem(
            value: _RoomAction.next,
            label: tr('Bài tiếp', 'Next song'),
            icon: Icons.skip_next_rounded,
          ),
        SpyPopoverItem(
          value: _RoomAction.deafen,
          label: deafened
              ? tr('Bật loa', 'Undeafen')
              : tr('Tắt tai nghe', 'Deafen'),
          icon: deafened ? Icons.headset_off_rounded : Icons.headphones_rounded,
        ),
        SpyPopoverItem(
          value: _RoomAction.share,
          label: screenSharing
              ? tr('Dừng chia sẻ màn hình', 'Stop sharing screen')
              : tr('Chia sẻ màn hình', 'Share screen'),
          icon: Icons.screen_share_outlined,
        ),
        if (c.isRadioBotActive)
          SpyPopoverItem(
            value: _RoomAction.botShare,
            label: c.radioBotScreenSharing
                ? tr('Tắt hình của bot', 'Hide bot video')
                : tr('Xem hình của bot', 'Watch bot video'),
            icon: Icons.live_tv_rounded,
          ),
        SpyPopoverItem(
          value: _RoomAction.settings,
          label: tr('Cài đặt Thoại & Video', 'Voice and video settings'),
          icon: Icons.tune_rounded,
        ),
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _RoomAction.next:
        _next?.call();
      case _RoomAction.deafen:
        onToggleDeafen();
      case _RoomAction.share:
        onToggleScreenShare();
      case _RoomAction.botShare:
        c.toggleRadioBotScreenShare();
      case _RoomAction.settings:
        showVoiceVideoSettingsDialog(context, c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final snap = c.snapshot;
    final bot = c.isRadioBotActive;
    final play = bot
        ? _RoundButton(
            palette: p,
            icon: c.radioBotMuted
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            tooltip: c.radioBotMuted
                ? tr('Bật tiếng bot', 'Unmute bot')
                : tr('Tắt tiếng bot', 'Mute bot'),
            accent: true,
            onTap: c.toggleRadioBotMute,
          )
        : _RoundButton(
            palette: p,
            icon: snap.isPlaying
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            tooltip: snap.isPlaying
                ? tr('Tạm dừng', 'Pause')
                : tr('Phát', 'Play'),
            accent: snap.hasTrack,
            color: snap.hasTrack ? null : p.textMuted,
            onTap: snap.hasTrack ? c.togglePause : null,
          );
    final mic = _RoundButton(
      palette: p,
      icon: c.micMuted ? Icons.mic_off_rounded : Icons.mic_none_rounded,
      tooltip: c.micMuted
          ? tr('Bật mic', 'Unmute mic')
          : tr('Tắt mic', 'Mute mic'),
      selected: c.micMuted,
      onTap: c.toggleMicMute,
    );
    final camera = _RoundButton(
      palette: p,
      icon: cameraOn ? Icons.videocam_rounded : Icons.videocam_off_outlined,
      tooltip: cameraOn
          ? tr('Tắt camera', 'Turn camera off')
          : tr('Bật camera', 'Turn camera on'),
      selected: cameraOn,
      onTap: onToggleCamera,
    );
    final watch = _RoundButton(
      palette: p,
      icon: Icons.smart_display_outlined,
      tooltip: tr('Xem YouTube cùng nhau', 'Watch YouTube together'),
      selected: watchPartyOpen,
      onTap: onToggleWatchParty,
    );
    final leave = Tooltip(
      message: tr('Rời phòng', 'Leave room'),
      child: SpyPillButton(
        palette: p,
        label: compact ? tr('Rời', 'Leave') : tr('Rời phòng', 'Leave room'),
        icon: compact ? null : Icons.logout_rounded,
        primary: true,
        height: 44,
        onTap: onLeave,
      ),
    );

    return SizedBox(
      height: compact ? 66 : ShellMetrics.playerHeight,
      child: SpyGlass(
        palette: p,
        blurEnabled: !c.profile.lowPowerEffects,
        radius: ShellMetrics.playerHeight / 2,
        padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 9),
        child: compact
            ? Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  play,
                  mic,
                  camera,
                  watch,
                  Builder(
                    builder: (anchor) => _RoundButton(
                      palette: p,
                      icon: Icons.more_horiz_rounded,
                      tooltip: tr('Thêm lựa chọn', 'More options'),
                      onTap: () => _openMore(anchor, context),
                    ),
                  ),
                  // Chữ tiếng Anh dài hơn, máy hẹp thì thu lại một chút.
                  Flexible(
                    child: FittedBox(fit: BoxFit.scaleDown, child: leave),
                  ),
                ],
              )
            : Row(
                children: [
                  play,
                  const SizedBox(width: 4),
                  _RoundButton(
                    palette: p,
                    icon: Icons.skip_next_rounded,
                    tooltip: tr('Bài tiếp', 'Next song'),
                    filled: false,
                    color: _next == null ? p.textMuted : null,
                    onTap: _next,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: bot
                        ? _BotVolume(controller: c, palette: p)
                        : _RoomProgress(controller: c, palette: p),
                  ),
                  const SizedBox(width: 12),
                  for (final button in [
                    mic,
                    _RoundButton(
                      palette: p,
                      icon: deafened
                          ? Icons.headset_off_rounded
                          : Icons.headphones_rounded,
                      tooltip: deafened
                          ? tr('Bật loa', 'Undeafen')
                          : tr('Tắt tai nghe', 'Deafen'),
                      selected: deafened,
                      onTap: onToggleDeafen,
                    ),
                    camera,
                    _RoundButton(
                      palette: p,
                      icon: Icons.screen_share_outlined,
                      tooltip: screenSharing
                          ? tr('Dừng chia sẻ màn hình', 'Stop sharing screen')
                          : tr('Chia sẻ màn hình', 'Share screen'),
                      selected: screenSharing,
                      onTap: onToggleScreenShare,
                    ),
                    if (bot)
                      _RoundButton(
                        palette: p,
                        icon: Icons.live_tv_rounded,
                        tooltip: c.radioBotScreenSharing
                            ? tr(
                                'Tắt chia sẻ màn hình Bot',
                                'Stop bot screen share',
                              )
                            : tr(
                                'Yêu cầu Bot chia sẻ màn hình',
                                'Ask the bot to share its screen',
                              ),
                        selected: c.radioBotScreenSharing,
                        onTap: c.toggleRadioBotScreenShare,
                      ),
                    watch,
                    _RoundButton(
                      palette: p,
                      icon: Icons.tune_rounded,
                      tooltip: tr(
                        'Cài đặt Thoại & Video',
                        'Voice and video settings',
                      ),
                      onTap: () => showVoiceVideoSettingsDialog(context, c),
                    ),
                  ]) ...[button, const SizedBox(width: 8)],
                  leave,
                ],
              ),
      ),
    );
  }
}

SliderThemeData _roomSliderTheme(BuildContext context, SpyPalette p) =>
    SliderTheme.of(context).copyWith(
      trackHeight: 5,
      activeTrackColor: p.textPrimary,
      inactiveTrackColor: p.textPrimary.withValues(alpha: 0.28),
      thumbColor: p.textPrimary,
      overlayColor: p.textPrimary.withValues(alpha: 0.12),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
    );

/// Kéo để tua; chỉ tua khi thả tay nên không giật tiếng trong lúc kéo.
class _RoomProgress extends StatefulWidget {
  const _RoomProgress({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_RoomProgress> createState() => _RoomProgressState();
}

class _RoomProgressState extends State<_RoomProgress> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final snap = c.snapshot;
    final duration = snap.durationSec.toDouble();
    final position = (_dragging ?? snap.positionSec).clamp(
      0.0,
      math.max(0.0, duration),
    );
    final style = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: p.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    String clock(double seconds) =>
        seconds < 1 ? '0:00' : formatTrackDuration(seconds.floor());
    return Row(
      children: [
        Text(clock(position.toDouble()), style: style),
        Expanded(
          child: SliderTheme(
            data: _roomSliderTheme(context, p),
            child: Slider(
              value: position.toDouble(),
              max: math.max(1, duration),
              semanticFormatterCallback: clock,
              onChanged: duration > 0
                  ? (v) => setState(() => _dragging = v)
                  : null,
              onChangeEnd: (v) async {
                await c.seekTo(v.round());
                if (mounted) setState(() => _dragging = null);
              },
            ),
          ),
        ),
        Text(clock(duration), style: style),
      ],
    );
  }
}

class _BotVolume extends StatelessWidget {
  const _BotVolume({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final volume = c.radioBotMuted ? 0.0 : c.radioBotVolume;
    final style = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: p.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          if (box.maxWidth >= 260)
            Text(tr('Âm lượng bot', 'Bot volume'), style: style),
          Expanded(
            child: SliderTheme(
              data: _roomSliderTheme(context, p),
              child: Slider(value: volume, onChanged: c.setRadioBotVolume),
            ),
          ),
          if (box.maxWidth >= 160)
            Text('${(volume * 100).round()}%', style: style),
        ],
      ),
    );
  }
}
