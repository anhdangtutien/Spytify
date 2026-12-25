part of '../spyjam_screen.dart';

Future<void> _showPinnedMessagesDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette p,
) async {
  final pinned = controller.spyMessages
      .where((m) => controller.pinnedMessageIds.contains(m.id))
      .toList();
  await showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(Icons.push_pin_rounded, size: 17, color: p.accent),
          const SizedBox(width: 8),
          Text(
            tr(
              'Tin nhắn đã ghim (${pinned.length})',
              'Pinned messages (${pinned.length})',
            ),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: pinned.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  tr(
                    'Chưa có tin nhắn nào được ghim trong kênh này. Rê chuột vào tin nhắn và bấm biểu tượng ghim để lưu lại.',
                    'No pinned messages in this channel yet. Hover over a message and press the pin icon to keep it here.',
                  ),
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: pinned.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final m = pinned[idx];
                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${m.senderName} · ${m.createdAt}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  m.body,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: tr('Bỏ ghim', 'Unpin'),
                            onPressed: () {
                              controller.togglePinSpyJamMessage(m.id);
                              Navigator.of(ctx).pop();
                            },
                            iconSize: 15,
                            color: p.textMuted,
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(tr('Đóng', 'Close')),
        ),
      ],
    ),
  );
}

Future<void> _showEditRadioStationDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette p, {
  required String serverId,
  required SpyJamChannelDto channel,
  required SpyJamChannelMeta meta,
}) async {
  final botNameCtrl = TextEditingController(text: meta.resolvedBotName);
  final streamUrlCtrl = TextEditingController(text: meta.streamUrl ?? '');
  final streamTitleCtrl = TextEditingController(text: meta.streamTitle ?? '');
  final backupCtrl = TextEditingController(text: meta.backupStreams.join('\n'));
  var currentBotAvatar = meta.botAvatar;
  var uploadingAvatar = false;
  var saving = false;

  InputDecoration fieldDeco(
    SpyPalette p, {
    required String label,
    String? hint,
    required IconData icon,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: TextStyle(fontSize: 14, color: p.textSecondary),
    hintStyle: TextStyle(fontSize: 14, color: p.textMuted),
    prefixIcon: Icon(icon, size: 16, color: p.textMuted),
    isDense: true,
    filled: true,
    fillColor: p.surfaceElevated,
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: p.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: p.accent, width: 1.3),
    ),
  );

  await showDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: 0.68),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) => Dialog(
        backgroundColor: p.dialogSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: p.borderStrong),
        ),
        child: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: p.success.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: p.success.withValues(alpha: 0.4),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.sensors_rounded,
                        size: 18,
                        color: p.success,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Chỉnh sửa trạm Radio', 'Edit radio station'),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            channel.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                      iconSize: 18,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(Icons.close_rounded, color: p.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: p.success, width: 1.8),
                        ),
                        child: ClipOval(
                          child: _buildSpyJamAvatarImage(
                            currentBotAvatar,
                            size: 52,
                            fallback: ColoredBox(
                              color: p.success.withValues(alpha: 0.16),
                              child: Icon(
                                Icons.music_note_rounded,
                                size: 22,
                                color: p.success,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Ảnh đại diện DJ Bot', 'DJ bot picture'),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tr(
                                'Tải ảnh PNG/JPG/WebP lên Cloud R2',
                                'Upload a PNG/JPG/WebP image to Cloud R2',
                              ),
                              style: TextStyle(
                                fontSize: 13,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: uploadingAvatar
                            ? null
                            : () async {
                                final picked =
                                    await Win32Bridge.pickImageFile();
                                if (picked == null || picked.isEmpty) return;
                                setDlg(() => uploadingAvatar = true);
                                final cdnUrl = await controller.uploadImageToR2(
                                  folder: 'avatars',
                                  scope: 'bot_${channel.id}',
                                  filePath: picked,
                                );
                                if (!ctx.mounted) return;
                                setDlg(() {
                                  currentBotAvatar = cdnUrl ?? picked;
                                  uploadingAvatar = false;
                                });
                              },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textPrimary,
                          side: BorderSide(color: p.borderStrong),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          shape: const StadiumBorder(),
                        ),
                        icon: uploadingAvatar
                            ? const SizedBox(
                                width: 13,
                                height: 13,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                ),
                              )
                            : const Icon(Icons.photo_camera_outlined, size: 15),
                        label: Text(
                          uploadingAvatar
                              ? tr('Đang tải...', 'Uploading...')
                              : tr('Đổi ảnh đại diện', 'Change picture'),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: botNameCtrl,
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                  decoration: fieldDeco(
                    p,
                    label: tr('Tên DJ Bot', 'DJ bot name'),
                    icon: Icons.smart_toy_outlined,
                  ),
                ),
                const SizedBox(height: 11),
                TextField(
                  controller: streamUrlCtrl,
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                  decoration: fieldDeco(
                    p,
                    label: 'Link YouTube / Video ID',
                    hint: 'https://www.youtube.com/watch?v=...',
                    icon: Icons.link_rounded,
                  ),
                ),
                const SizedBox(height: 11),
                TextField(
                  controller: streamTitleCtrl,
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                  decoration: fieldDeco(
                    p,
                    label: tr('Tên hiển thị luồng phát', 'Stream display name'),
                    icon: Icons.title_rounded,
                  ),
                ),
                const SizedBox(height: 11),
                TextField(
                  controller: backupCtrl,
                  minLines: 2,
                  maxLines: 3,
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                  decoration: fieldDeco(
                    p,
                    label: tr(
                      'Luồng dự phòng 24/7 (mỗi dòng 1 URL)',
                      '24/7 backup streams (one URL per line)',
                    ),
                    icon: Icons.queue_music_rounded,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                      child: Text(tr('Hủy', 'Cancel')),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: (saving || uploadingAvatar)
                          ? null
                          : () async {
                              setDlg(() => saving = true);
                              final backups = backupCtrl.text
                                  .split('\n')
                                  .map((s) => s.trim())
                                  .where((s) => s.isNotEmpty)
                                  .toList();
                              final ok = await controller
                                  .updateRadioStationChannel(
                                    serverId: serverId,
                                    channelId: channel.id,
                                    channelName: channel.name,
                                    botName: botNameCtrl.text.trim(),
                                    botAvatar: currentBotAvatar,
                                    streamUrl: streamUrlCtrl.text.trim(),
                                    streamTitle: streamTitleCtrl.text.trim(),
                                    backupStreams: backups,
                                  );
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? tr(
                                              'Đã lưu cấu hình trạm Radio lên Cloud.',
                                              'Radio station saved to the Cloud.',
                                            )
                                          : tr(
                                              'Đã cập nhật cục bộ (cần quyền chủ/mod để lưu lên Cloud).',
                                              'Updated on this device (only the owner or a Mod can save to the Cloud).',
                                            ),
                                      style: const TextStyle(fontSize: 14),
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              }
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 11,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        saving
                            ? tr('Đang lưu...', 'Saving...')
                            : tr('Lưu trạm', 'Save station'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  botNameCtrl.dispose();
  streamUrlCtrl.dispose();
  streamTitleCtrl.dispose();
  backupCtrl.dispose();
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
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        tr('Chọn Album để chia sẻ', 'Choose an album to share'),
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
      content: SizedBox(
        width: 360,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: controller.albums.length,
            itemBuilder: (itemCtx, idx) {
              final alb = controller.albums[idx];
              return ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: Icon(Icons.album_rounded, color: p.accent, size: 18),
                title: Text(
                  alb.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                subtitle: Text(
                  tr('${alb.trackCount} bài hát', '${alb.trackCount} songs'),
                  style: TextStyle(fontSize: 13, color: p.textMuted),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onPick(alb);
                },
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(
            tr('Đóng', 'Close'),
            style: TextStyle(color: p.textSecondary),
          ),
        ),
      ],
    ),
  );
}
