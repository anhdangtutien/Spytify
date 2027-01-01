part of '../spyjam_screen.dart';

Future<void> _showPinnedMessagesDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette p,
) => showDialog<void>(
  context: context,
  builder: (_) => ListenableBuilder(
    listenable: controller,
    builder: (_, _) {
      final pinned = controller.pinnedSpyMessages;
      return SpyDialog(
        palette: p,
        title: tr('Tin nhắn đã ghim', 'Pinned messages'),
        subtitle: pinned.isEmpty
            ? tr(
                'Kênh này chưa có tin nào được ghim. Chủ máy chủ và Mod ghim được tin từ nút ba chấm cạnh tin nhắn.',
                'No pinned messages in this channel yet. The owner and Mods can pin one from the three-dot button next to it.',
              )
            : null,
        body: pinned.isEmpty
            ? null
            : Column(
                children: [
                  for (final m in pinned)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.senderName,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    _chatTimeLabel(m.createdAt),
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text.rich(
                                    TextSpan(
                                      children: _chatSpans(
                                        context,
                                        controller,
                                        m.body,
                                        serverId: controller.activeServerId,
                                        senderId: m.senderId,
                                        size: 15,
                                      ),
                                    ),
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 1.45,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (controller.canPinSpyMessage(m))
                            IconButton(
                              tooltip: tr('Bỏ ghim', 'Unpin'),
                              onPressed: () =>
                                  controller.togglePinSpyJamMessage(m),
                              iconSize: 20,
                              color: p.textSecondary,
                              icon: const Icon(Icons.push_pin_rounded),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
      );
    },
  ),
);

Future<void> _showEditRadioStationDialog(
  BuildContext context,
  FerrumController controller, {
  required String serverId,
  required SpyJamChannelDto channel,
  required SpyJamChannelMeta meta,
}) => showDialog<void>(
  context: context,
  builder: (_) => _RadioStationDialog(
    controller: controller,
    serverId: serverId,
    channel: channel,
    meta: meta,
  ),
);

class _RadioStationDialog extends StatefulWidget {
  const _RadioStationDialog({
    required this.controller,
    required this.serverId,
    required this.channel,
    required this.meta,
  });

  final FerrumController controller;
  final String serverId;
  final SpyJamChannelDto channel;
  final SpyJamChannelMeta meta;

  @override
  State<_RadioStationDialog> createState() => _RadioStationDialogState();
}

class _RadioStationDialogState extends State<_RadioStationDialog> {
  late final _botName = TextEditingController(
    text: widget.meta.resolvedBotName,
  );
  late final _url = TextEditingController(text: widget.meta.streamUrl ?? '');
  late final _title = TextEditingController(
    text: widget.meta.streamTitle ?? '',
  );
  late final _backups = TextEditingController(
    text: widget.meta.backupStreams.join('\n'),
  );
  late String? _avatar = widget.meta.botAvatar;
  bool _uploading = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _botName.dispose();
    _url.dispose();
    _title.dispose();
    _backups.dispose();
    super.dispose();
  }

  Future<void> _pickPicture() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || path.isEmpty || !mounted) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    final url = await widget.controller.uploadImageToR2(
      folder: 'avatars',
      scope: 'bot_${widget.channel.id}',
      filePath: path,
    );
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (url == null) {
        _error = widget.controller.uploadError;
      } else {
        _avatar = url;
      }
    });
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final ok = await widget.controller.updateRadioStationChannel(
      serverId: widget.serverId,
      channelId: widget.channel.id,
      channelName: widget.channel.name,
      botName: _botName.text.trim(),
      botAvatar: _avatar,
      streamUrl: _url.text.trim(),
      streamTitle: _title.text.trim(),
      backupStreams: [
        for (final line in _backups.text.split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ],
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _error = tr(
        'Mới đổi trên máy này. Chỉ chủ server hoặc Mod lưu được cho mọi người, hoặc mạng đang lỗi.',
        'Changed on this device only. Saving for everyone needs the owner or a Mod, or the connection failed.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final busy = _uploading || _saving;
    return SpyDialog(
      palette: p,
      title: tr('Trạm radio', 'Radio station'),
      subtitle: widget.channel.name,
      dismissible: !busy,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SpyProfileAvatar(
                palette: p,
                name: _botName.text.trim(),
                image: _avatar,
                size: 72,
              ),
              const SizedBox(width: 16),
              SpyPillButton(
                palette: p,
                label: tr('Đổi ảnh', 'Change picture'),
                height: 44,
                busy: _uploading,
                onTap: busy ? null : _pickPicture,
              ),
            ],
          ),
          const SizedBox(height: 20),
          SpyField(
            palette: p,
            controller: _botName,
            label: tr('Tên DJ', 'DJ name'),
            enabled: !_saving,
          ),
          const SizedBox(height: 16),
          SpyField(
            palette: p,
            controller: _url,
            label: tr('Link YouTube', 'YouTube link'),
            hint: 'https://www.youtube.com/watch?v=...',
            keyboardType: TextInputType.url,
            enabled: !_saving,
          ),
          const SizedBox(height: 16),
          SpyField(
            palette: p,
            controller: _title,
            label: tr('Tên luồng phát', 'Stream title'),
            enabled: !_saving,
          ),
          const SizedBox(height: 16),
          SpyField(
            palette: p,
            controller: _backups,
            label: tr(
              'Link dự phòng, mỗi dòng một link',
              'Backup links, one per line',
            ),
            maxLines: 3,
            enabled: !_saving,
          ),
          if (_error != null) SpyDialogError(palette: p, message: _error!),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Lưu trạm', 'Save station'),
          primary: true,
          busy: _saving,
          onTap: busy ? null : _save,
        ),
      ],
    );
  }
}

Future<void> _showShareAlbumPicker(
  BuildContext context,
  FerrumController controller,
  SpyPalette p, {
  required ValueChanged<AlbumSummary> onPick,
}) async {
  if (controller.albums.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Bạn chưa có album nào để chia sẻ. Hãy tạo album trong mục Album của bạn.',
            'You have no albums to share yet. Create one in Your albums.',
          ),
          style: TextStyle(fontSize: 14),
        ),
        duration: Duration(seconds: 2),
      ),
    );
    return;
  }
  final picked = await showDialog<AlbumSummary>(
    context: context,
    builder: (ctx) => SpyDialog(
      palette: p,
      title: tr('Chia sẻ album', 'Share an album'),
      scrollable: false,
      body: ListView.builder(
        shrinkWrap: true,
        itemCount: controller.albums.length,
        itemBuilder: (_, index) {
          final album = controller.albums[index];
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            leading: Icon(
              Icons.album_outlined,
              color: p.textSecondary,
              size: 24,
            ),
            title: Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            subtitle: Text(
              tr('${album.trackCount} bài', '${album.trackCount} songs'),
              style: TextStyle(fontSize: 14, color: p.textSecondary),
            ),
            onTap: () => Navigator.of(ctx).pop(album),
          );
        },
      ),
    ),
  );
  if (picked != null) onPick(picked);
}
