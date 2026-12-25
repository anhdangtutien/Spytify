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
      backgroundColor: p.isLight ? Colors.white : const Color(0xFF101118),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.borderStrong),
      ),
      title: Row(
        children: [
          Icon(Icons.push_pin_rounded, size: 17, color: p.accent),
          const SizedBox(width: 8),
          Text(
            'Tin nhắn đã ghim (${pinned.length})',
            style: TextStyle(
              fontSize: 14.5,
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
                  'Chưa có tin nhắn nào được ghim trong kênh này. Rê chuột vào tin nhắn và bấm biểu tượng ghim để lưu lại.',
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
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
                        borderRadius: BorderRadius.circular(10),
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
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  m.body,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Bỏ ghim',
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
          child: const Text('Đóng'),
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
    labelStyle: TextStyle(fontSize: 12, color: p.textSecondary),
    hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
    prefixIcon: Icon(icon, size: 16, color: p.textMuted),
    isDense: true,
    filled: true,
    fillColor: p.isLight ? p.surface : const Color(0xFF161822),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: p.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: p.accent, width: 1.3),
    ),
  );

  await showDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: 0.68),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) => Dialog(
        backgroundColor: p.isLight ? Colors.white : const Color(0xFF101118),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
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
                        color: const Color(0xFF10B981).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF10B981).withValues(alpha: 0.4),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.sensors_rounded,
                        size: 18,
                        color: Color(0xFF34D399),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chỉnh sửa trạm Radio',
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
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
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
                    color: p.isLight ? p.surface : const Color(0xFF161822),
                    borderRadius: BorderRadius.circular(12),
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
                          border: Border.all(
                            color: const Color(0xFF10B981),
                            width: 1.8,
                          ),
                        ),
                        child: ClipOval(
                          child: _buildSpyJamAvatarImage(
                            currentBotAvatar,
                            size: 52,
                            fallback: ColoredBox(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.16),
                              child: const Icon(
                                Icons.music_note_rounded,
                                size: 22,
                                color: Color(0xFF34D399),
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
                              'Ảnh đại diện DJ Bot',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Tải ảnh PNG/JPG/WebP lên Cloud R2',
                              style: TextStyle(
                                fontSize: 11,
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
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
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
                          uploadingAvatar ? 'Đang tải...' : 'Đổi ảnh đại diện',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: botNameCtrl,
                  style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                  decoration: fieldDeco(
                    p,
                    label: 'Tên DJ Bot',
                    icon: Icons.smart_toy_outlined,
                  ),
                ),
                const SizedBox(height: 11),
                TextField(
                  controller: streamUrlCtrl,
                  style: TextStyle(fontSize: 12.5, color: p.textPrimary),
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
                  style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                  decoration: fieldDeco(
                    p,
                    label: 'Tên hiển thị luồng phát',
                    icon: Icons.title_rounded,
                  ),
                ),
                const SizedBox(height: 11),
                TextField(
                  controller: backupCtrl,
                  minLines: 2,
                  maxLines: 3,
                  style: TextStyle(fontSize: 12, color: p.textPrimary),
                  decoration: fieldDeco(
                    p,
                    label: 'Luồng dự phòng 24/7 (mỗi dòng 1 URL)',
                    icon: Icons.queue_music_rounded,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                      child: const Text('Hủy'),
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
                                          ? 'Đã lưu cấu hình trạm Radio lên Cloud.'
                                          : 'Đã cập nhật cục bộ (cần quyền chủ/mod để lưu lên Cloud).',
                                      style: const TextStyle(fontSize: 12),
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
                      child: Text(saving ? 'Đang lưu...' : 'Lưu trạm'),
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

Future<void> _showCreateChannelDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette p, {
  required String kind,
}) async {
  final isVoice = kind == 'voice';
  if (!isVoice) {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border),
        ),
        title: Text(
          'Tạo kênh chat mới',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(fontSize: 13, color: p.textPrimary),
          decoration: InputDecoration(
            hintText: 'vd: nhạc-chill',
            hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
            isDense: true,
            filled: true,
            fillColor: p.background,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Hủy', style: TextStyle(color: p.textSecondary)),
          ),
          FilledButton(
            onPressed: () {
              final name = ctrl.text.trim();
              if (name.isNotEmpty) {
                controller.createSpyJamChannel(name: name, kind: kind);
              }
              Navigator.of(ctx).pop();
            },
            style: FilledButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
            ),
            child: const Text('Tạo'),
          ),
        ],
      ),
    );
    return;
  }

  await showDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    builder: (_) =>
        _CreateVoiceOrRadioDialog(controller: controller, palette: p),
  );
}

class _CreateVoiceOrRadioDialog extends StatefulWidget {
  const _CreateVoiceOrRadioDialog({
    required this.controller,
    required this.palette,
  });

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_CreateVoiceOrRadioDialog> createState() =>
      _CreateVoiceOrRadioDialogState();
}

class _CreateVoiceOrRadioDialogState extends State<_CreateVoiceOrRadioDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _backupCtrl = TextEditingController();
  bool _isRadio = false;
  String _selectedBotId = 'usr_host';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _titleCtrl.dispose();
    _backupCtrl.dispose();
    super.dispose();
  }

  InputDecoration _fieldDeco(SpyPalette p, String hint) => InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
    isDense: true,
    filled: true,
    fillColor: p.isLight ? p.surface : const Color(0xFF151720),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: p.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: p.accent),
    ),
  );

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final backups = _backupCtrl.text
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    widget.controller.createSpyJamChannel(
      name: name,
      kind: 'voice',
      isRadio: _isRadio,
      djBotId: _isRadio ? _selectedBotId : null,
      customStreamUrl: (_isRadio && _selectedBotId == 'custom')
          ? _urlCtrl.text.trim()
          : null,
      customStreamTitle: (_isRadio && _selectedBotId == 'custom')
          ? _titleCtrl.text.trim()
          : null,
      customBackupStreams: (_isRadio && _selectedBotId == 'custom')
          ? backups
          : const [],
    );
    Navigator.of(context, rootNavigator: true).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final opaqueSurface = p.isLight ? Colors.white : const Color(0xFF101118);
    final canCreate = _nameCtrl.text.trim().isNotEmpty;

    return Dialog(
      backgroundColor: opaqueSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 390, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _isRadio ? 'Tạo trạm Radio 24/24' : 'Tạo phòng thoại mới',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () =>
                        Navigator.of(context, rootNavigator: true).pop(),
                    iconSize: 17,
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _nameCtrl,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _submit(),
                      style: TextStyle(fontSize: 13, color: p.textPrimary),
                      decoration: _fieldDeco(
                        p,
                        _isRadio ? 'Trạm Radio 24/7' : 'Tên phòng thoại...',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: p.isLight
                            ? p.surfaceElevated
                            : const Color(0xFF171923),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          for (final opt in const [
                            (false, Icons.mic_none_rounded, 'Thoại'),
                            (true, Icons.sensors_rounded, 'Radio 24/24'),
                          ])
                            Expanded(
                              child: SpyHoverImpact(
                                scale: 1.015,
                                glowColor: p.accent,
                                glowAlpha: 0.08,
                                glowBlur: 6,
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  onTap: () =>
                                      setState(() => _isRadio = opt.$1),
                                  borderRadius: BorderRadius.circular(8),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _isRadio == opt.$1
                                          ? (p.isLight
                                                ? const Color(0xFF0F172A)
                                                : Colors.white)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          opt.$2,
                                          size: 14,
                                          color: _isRadio == opt.$1
                                              ? (p.isLight
                                                    ? Colors.white
                                                    : const Color(0xFF09090D))
                                              : p.textSecondary,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          opt.$3,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: _isRadio == opt.$1
                                                ? (p.isLight
                                                      ? Colors.white
                                                      : const Color(0xFF09090D))
                                                : p.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_isRadio) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Trạm phát nhạc',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final preset in kSpyJamRadioPresets)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: SpyHoverImpact(
                            scale: 1.01,
                            glowColor: p.accent,
                            glowAlpha: 0.08,
                            glowBlur: 6,
                            borderRadius: BorderRadius.circular(9),
                            child: InkWell(
                              onTap: () =>
                                  setState(() => _selectedBotId = preset.id),
                              borderRadius: BorderRadius.circular(9),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: _selectedBotId == preset.id
                                      ? (p.isLight
                                            ? p.surfaceElevated
                                            : const Color(0xFF232634))
                                      : (p.isLight
                                            ? p.surface
                                            : const Color(0xFF14161F)),
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: _selectedBotId == preset.id
                                        ? p.borderStrong
                                        : p.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text.rich(
                                        TextSpan(
                                          children: [
                                            TextSpan(
                                              text: preset.name,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            TextSpan(
                                              text: ' · ${preset.subtitle}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (_selectedBotId == preset.id) ...[
                                      const SizedBox(width: 6),
                                      Icon(
                                        Icons.check_rounded,
                                        size: 15,
                                        color: p.textPrimary,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_selectedBotId == 'custom') ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: p.isLight
                                ? p.surface
                                : const Color(0xFF14161F),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Link YouTube hoặc ID video',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 5),
                              TextField(
                                controller: _urlCtrl,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textPrimary,
                                ),
                                decoration: _fieldDeco(
                                  p,
                                  'https://www.youtube.com/watch?v=...',
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Tên hiển thị trạm (tùy chọn)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 5),
                              TextField(
                                controller: _titleCtrl,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textPrimary,
                                ),
                                decoration: _fieldDeco(
                                  p,
                                  'VD: Nhạc Lofi Anime Chữa Lành',
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Luồng dự phòng 24/7 (mỗi dòng 1 URL)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 5),
                              TextField(
                                controller: _backupCtrl,
                                minLines: 2,
                                maxLines: 3,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textPrimary,
                                ),
                                decoration: _fieldDeco(
                                  p,
                                  'https://www.youtube.com/watch?v=...\nhttps://www.youtube.com/watch?v=...',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context, rootNavigator: true).pop(),
                    child: Text(
                      'Hủy',
                      style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: canCreate ? _submit : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.isLight
                          ? const Color(0xFF0F172A)
                          : Colors.white,
                      foregroundColor: p.isLight
                          ? Colors.white
                          : const Color(0xFF09090D),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                    ),
                    child: Text(
                      _isRadio ? 'Tạo trạm Radio' : 'Tạo phòng',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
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
      const SnackBar(
        content: Text(
          'Bạn chưa có album nào để chia sẻ. Hãy tạo album trong mục Album của bạn.',
          style: TextStyle(fontSize: 12),
        ),
        duration: Duration(seconds: 2),
      ),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.dialogSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.borderStrong),
      ),
      title: Text(
        'Chọn Album để chia sẻ',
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
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                subtitle: Text(
                  '${alb.trackCount} bài hát',
                  style: TextStyle(fontSize: 11, color: p.textMuted),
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
          child: Text('Đóng', style: TextStyle(color: p.textSecondary)),
        ),
      ],
    ),
  );
}
