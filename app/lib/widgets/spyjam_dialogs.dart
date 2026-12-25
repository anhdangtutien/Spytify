import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/avatar_crop_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_invite_panel.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

Future<void> showBotCustomizerDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) =>
        _BotCustomizerDialog(controller: controller, palette: palette),
  );
}

class _BotCustomizerDialog extends StatefulWidget {
  const _BotCustomizerDialog({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_BotCustomizerDialog> createState() => _BotCustomizerDialogState();
}

class _BotCustomizerDialogState extends State<_BotCustomizerDialog> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: widget.controller.customBotName,
  );
  late String _prefix = widget.controller.customBotPrefix;
  String? _avatarUrl;
  bool _uploadingAvatar = false;
  String _mode = 'DJ Tự động';
  String _emoji = '🤖';
  Color _accent = const Color(0xFF4DFF94);

  static const _prefixes = ['/', '!', '.'];
  static const _modes = ['DJ Tự động', 'Trợ lý tìm nhạc', 'Chào mừng'];

  static String _modeLabel(String mode) => switch (mode) {
    'DJ Tự động' => tr(mode, 'Auto DJ'),
    'Trợ lý tìm nhạc' => tr(mode, 'Music finder'),
    _ => tr(mode, 'Welcome'),
  };
  static const _emojis = ['🤖', '🎧', '💿', '⚡', '🦊', '🚀'];
  static const _colors = [
    Color(0xFF4DFF94),
    Color(0xFF38BDF8),
    Color(0xFFF43F5E),
    Color(0xFF8B5CF6),
    Color(0xFFF59E0B),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Dialog(
      backgroundColor: p.dialogSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _accent.withValues(alpha: 0.45),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(_emoji, style: const TextStyle(fontSize: 20)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Tạo / Tùy biến Bot', 'Create / customize bot'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                tr('Tên Bot', 'Bot name'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _nameCtrl,
                style: TextStyle(fontSize: 14, color: p.textPrimary),
                decoration: InputDecoration(
                  hintText: tr('Nhập tên Bot...', 'Enter bot name...'),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr('Tiền tố lệnh', 'Command prefix'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _prefixes.map((pr) {
                  final sel = _prefix == pr;
                  return ChoiceChip(
                    label: Text(pr),
                    selected: sel,
                    onSelected: (_) => setState(() => _prefix = pr),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Text(
                tr('Chế độ hoạt động', 'Mode'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _modes.map((m) {
                  final sel = _mode == m;
                  return ChoiceChip(
                    label: Text(
                      _modeLabel(m),
                      style: const TextStyle(fontSize: 13),
                    ),
                    selected: sel,
                    onSelected: (_) => setState(() => _mode = m),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Text(
                tr('Ảnh đại diện Bot', 'Bot picture'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(color: _accent.withValues(alpha: 0.5)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child:
                        (_avatarUrl ?? widget.controller.customBotAvatarUrl) !=
                                null &&
                            (_avatarUrl ??
                                    widget.controller.customBotAvatarUrl)!
                                .startsWith('http')
                        ? Image.network(
                            (_avatarUrl ??
                                widget.controller.customBotAvatarUrl)!,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Text(
                              _emoji,
                              style: const TextStyle(fontSize: 20),
                            ),
                            cacheWidth: 160,
                          )
                        : Text(_emoji, style: const TextStyle(fontSize: 20)),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: _uploadingAvatar
                        ? null
                        : () async {
                            final picked = await Win32Bridge.pickImageFile();
                            if (picked == null || picked.isEmpty) return;
                            setState(() => _uploadingAvatar = true);
                            final cdnUrl = await widget.controller
                                .uploadImageToR2(
                                  folder: 'avatars',
                                  scope: 'bot_custom',
                                  filePath: picked,
                                );
                            if (!mounted) return;
                            setState(() {
                              _avatarUrl = cdnUrl ?? picked;
                              _uploadingAvatar = false;
                            });
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.borderStrong),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    icon: _uploadingAvatar
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 1.8),
                          )
                        : const Icon(Icons.photo_camera_outlined, size: 15),
                    label: Text(
                      _uploadingAvatar
                          ? tr('Đang tải...', 'Uploading...')
                          : tr('Đăng ảnh đại diện', 'Upload picture'),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                tr('Biểu tượng & Màu nhấn', 'Icon and accent color'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ..._emojis.map((em) {
                    final sel = _emoji == em;
                    return InkWell(
                      onTap: () => setState(() => _emoji = em),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sel
                              ? p.accent.withValues(alpha: 0.18)
                              : p.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: sel ? p.accent : p.border),
                        ),
                        child: Text(em, style: const TextStyle(fontSize: 15)),
                      ),
                    );
                  }),
                  const SizedBox(width: 6),
                  ..._colors.map((c) {
                    final sel = _accent == c;
                    return InkWell(
                      onTap: () => setState(() => _accent = c),
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: sel ? p.textPrimary : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textSecondary,
                      side: BorderSide(color: p.border),
                    ),
                    child: Text(tr('Hủy', 'Cancel')),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _uploadingAvatar
                        ? null
                        : () {
                            final botName = _nameCtrl.text.trim().isEmpty
                                ? 'Rhythm'
                                : _nameCtrl.text.trim();
                            widget.controller.updateCustomBotConfig(
                              name: botName,
                              prefix: _prefix,
                              avatarUrl: _avatarUrl,
                            );
                            final messenger = ScaffoldMessenger.maybeOf(
                              context,
                            );
                            Navigator.of(context).pop();
                            messenger?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  tr(
                                    'Đã lưu Bot "$botName" ($_prefix · ${_modeLabel(_mode)}).',
                                    'Bot "$botName" saved ($_prefix · ${_modeLabel(_mode)}).',
                                  ),
                                  style: const TextStyle(fontSize: 14),
                                ),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                    ),
                    icon: const Icon(Icons.check_rounded, size: 15),
                    label: Text(tr('Lưu cấu hình Bot', 'Save bot')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showSpyJamInviteDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette, {
  required bool isVoice,
  required String channelName,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) => _SpyJamInviteDialog(
      controller: controller,
      palette: palette,
      isVoice: isVoice,
      channelName: channelName,
    ),
  );
}

class _SpyJamInviteDialog extends StatelessWidget {
  const _SpyJamInviteDialog({
    required this.controller,
    required this.palette,
    required this.isVoice,
    required this.channelName,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final bool isVoice;
  final String channelName;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final selfId = c.authSession.userId.trim();
    final members =
        c.spyMembers.where((m) => selfId.isEmpty || m.id != selfId).toList()
          ..sort((a, b) {
            if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
            return a.displayName.toLowerCase().compareTo(
              b.displayName.toLowerCase(),
            );
          });
    return SpyDialog(
      palette: palette,
      title: isVoice
          ? tr('Mời vào phòng nghe', 'Invite to listening room')
          : tr('Mời vào kênh', 'Invite to channel'),
      subtitle: channelName,
      width: 500,
      body: SpyInvitePanel(
        palette: palette,
        link: c.buildRealInviteLink(
          serverId: c.activeServerId ?? 'srv_spytify_official',
          channelId: isVoice ? c.voiceChannelId : c.activeChannelId,
          isVoice: isVoice,
        ),
        people: members,
        emptyText: tr(
          'Máy chủ này chưa có thành viên nào khác. Sao chép link ở trên để gửi cho bạn bè.',
          'This server has no other members yet. Copy the link above to send to friends.',
        ),
        onInvite: (m) => c.sendVoiceInviteToMember(
          m,
          isVoice: isVoice,
          channelName: channelName,
        ),
      ),
    );
  }
}

Future<void> showMemberProfileDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette, {
  required String name,
  required String handle,
  String? role,
  VoidCallback? onMessage,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.7),
    builder: (_) => _MemberProfileDialog(
      controller: controller,
      palette: palette,
      name: name,
      handle: handle,
      role: role ?? tr('Thành viên', 'Member'),
      onMessage: onMessage,
    ),
  );
}

class _MemberProfileDialog extends StatelessWidget {
  const _MemberProfileDialog({
    required this.controller,
    required this.palette,
    required this.name,
    required this.handle,
    required this.role,
    this.onMessage,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String name;
  final String handle;
  final String role;
  final VoidCallback? onMessage;

  static final Map<String, Uint8List> _memberAvatarCache = {};

  static Uint8List? _decodeMemberAvatar(String source) {
    final clean = source.trim();
    final cached = _memberAvatarCache[clean];
    if (cached != null) return cached;
    final comma = clean.indexOf(',');
    if (comma < 0) return null;
    try {
      final bytes = base64Decode(clean.substring(comma + 1));
      if (_memberAvatarCache.length > 48) {
        _memberAvatarCache.remove(_memberAvatarCache.keys.first);
      }
      _memberAvatarCache[clean] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _buildAvatarContent(String? avatarUrl, SpyPalette p) {
    final fallback = Text(
      name.isEmpty ? '?' : name[0].toUpperCase(),
      style: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: p.accent,
      ),
    );
    final url = avatarUrl?.trim() ?? '';
    if (url.isEmpty) return fallback;
    if (url.startsWith('data:image/')) {
      final bytes = _decodeMemberAvatar(url);
      if (bytes == null) return fallback;
      return ClipOval(
        child: Image.memory(
          bytes,
          width: 60,
          height: 60,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => fallback,
          cacheWidth: 240,
        ),
      );
    }
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          url,
          width: 60,
          height: 60,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => fallback,
          cacheWidth: 240,
        ),
      );
    }
    return fallback;
  }

  Color? _parseHexColor(String? raw) {
    final clean = (raw ?? '').trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final parsed = int.tryParse('FF$clean', radix: 16);
      if (parsed != null) return Color(parsed);
    } else if (clean.length == 8) {
      final parsed = int.tryParse(clean, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return null;
  }

  Widget _buildMemberBannerContent(
    String? bannerUrl,
    String? bannerColor,
    SpyPalette p,
  ) {
    final hex = _parseHexColor(bannerColor);
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            hex ?? const Color(0xFF1E293B),
            p.accent.withValues(alpha: 0.5),
          ],
        ),
      ),
    );
    final src = bannerUrl?.trim() ?? '';
    if (src.isEmpty) return fallback;
    if (src.startsWith('data:image/')) {
      final bytes = _decodeMemberAvatar(src);
      if (bytes == null) return fallback;
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
        cacheWidth: 512,
      );
    }
    if (src.startsWith('http://') || src.startsWith('https://')) {
      return Image.network(
        src,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
        cacheWidth: 512,
      );
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final opaqueSurface = p.dialogSurface;
    final opaqueAvatarBg = p.surfaceElevated;
    final nameLower = name.trim().toLowerCase();
    SpyJamMember? matchedMember;
    for (final m in controller.spyMembers) {
      if (m.displayName.trim().toLowerCase() == nameLower ||
          m.username.trim().toLowerCase() == handle.trim().toLowerCase()) {
        matchedMember = m;
        break;
      }
    }
    final memberBio = matchedMember?.bio?.trim();
    final bioText = (memberBio != null && memberBio.isNotEmpty)
        ? memberBio
        : tr(
            'Thành viên Spytify từ hệ thống cộng đồng.',
            'Spytify community member.',
          );

    return Dialog(
      backgroundColor: opaqueSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 106,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildMemberBannerContent(
                      matchedMember?.bannerUrl,
                      matchedMember?.bannerColor,
                      p,
                    ),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.58),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Text(
                          role,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Transform.translate(
                          offset: const Offset(0, -28),
                          child: Container(
                            width: 60,
                            height: 60,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: opaqueAvatarBg,
                              border: Border.all(
                                color: opaqueSurface,
                                width: 3.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: SizedBox.expand(
                              child: _buildAvatarContent(
                                matchedMember?.avatarUrl,
                                p,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        FilledButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                            onMessage?.call();
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: p.textPrimary,
                            foregroundColor: p.canvas,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: Text(
                            tr('Nhắn tin', 'Message'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () {
                            final id = handle.replaceFirst('@', '');
                            controller.startDmPrivateCall(
                              friendName: name,
                              member: controller.spyMembers
                                  .where((m) => m.username == id)
                                  .firstOrNull,
                            );
                            Navigator.of(context).pop();
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: Text(
                            tr('Gọi', 'Call'),
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '@$handle',
                      style: TextStyle(fontSize: 13, color: p.textMuted),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr('Tiểu sử', 'Bio'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        bioText,
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Builder(
                      builder: (context) {
                        final tags = matchedMember?.tags ?? const <SpyJamTag>[];
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr(
                                'Sở thích · ${tags.length}',
                                'Interests · ${tags.length}',
                              ),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            if (tags.isEmpty)
                              Text(
                                tr(
                                  'Chưa có thẻ sở thích.',
                                  'No interests yet.',
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: p.textMuted,
                                ),
                              )
                            else
                              Wrap(
                                spacing: 5,
                                runSpacing: 5,
                                children: [
                                  for (final tag in tags)
                                    Builder(
                                      builder: (_) {
                                        final c =
                                            _parseHexColor(tag.color) ??
                                            p.accent;
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                            border: Border.all(
                                              color: c.withValues(alpha: 0.42),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (tag.icon != null &&
                                                  tag.icon!.isNotEmpty) ...[
                                                Text(
                                                  tag.icon!,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                              ] else ...[
                                                Container(
                                                  width: 6,
                                                  height: 6,
                                                  decoration: BoxDecoration(
                                                    color: c,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                                const SizedBox(width: 5),
                                              ],
                                              Text(
                                                tag.name,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: c,
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showSpyJamProfileEditorDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) {
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (_) =>
        _SpyJamProfileEditorDialog(controller: controller, palette: palette),
  );
}

class _SpyJamProfileEditorDialog extends StatefulWidget {
  const _SpyJamProfileEditorDialog({
    required this.controller,
    required this.palette,
  });

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_SpyJamProfileEditorDialog> createState() =>
      _SpyJamProfileEditorDialogState();
}

class _SpyJamProfileEditorDialogState
    extends State<_SpyJamProfileEditorDialog> {
  static const List<String> _bannerSwatches = [
    '#18181B',
    '#273347',
    '#2F368A',
    '#5B21B6',
    '#831843',
    '#7F1D1D',
    '#14532D',
    '#172554',
  ];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _thoughtCtrl;
  late final TextEditingController _bioCtrl;
  late String _bannerColor;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _nameCtrl = TextEditingController(text: c.authSession.displayName.trim());
    _thoughtCtrl = TextEditingController(text: c.profileThought);
    _bioCtrl = TextEditingController(text: c.profileBio);
    _bannerColor = c.profileBannerColor.trim().isNotEmpty
        ? c.profileBannerColor.trim()
        : '#18181B';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _thoughtCtrl.dispose();
    _bioCtrl.dispose();
    super.dispose();
  }

  Widget _mediaImage(
    String? raw, {
    required Widget fallback,
    bool circle = false,
  }) {
    final src = raw?.trim() ?? '';
    if (src.isEmpty) return fallback;
    Widget img;
    if (src.startsWith('data:image/')) {
      try {
        final comma = src.indexOf(',');
        final bytes = base64Decode(comma >= 0 ? src.substring(comma + 1) : src);
        img = Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => fallback,
          cacheWidth: 1024,
        );
      } catch (_) {
        return fallback;
      }
    } else if (src.startsWith('http://') || src.startsWith('https://')) {
      img = Image.network(
        src,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
        cacheWidth: 1024,
      );
    } else {
      final f = File(src);
      if (!f.existsSync()) return fallback;
      img = Image.file(
        f,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback,
        cacheWidth: 1024,
      );
    }
    return circle ? ClipOval(child: SizedBox.expand(child: img)) : img;
  }

  Future<void> _pickAvatar() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    final cropped = await showAvatarCropDialog(
      context,
      path,
      palette: widget.palette,
      title: tr('Cắt ảnh đại diện', 'Crop profile picture'),
      aspectRatio: 1.0,
    );
    if (cropped != null && mounted) {
      widget.controller.setProfileAvatarPath(cropped);
      setState(() {});
    }
  }

  Future<void> _pickBanner() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    final cropped = await showAvatarCropDialog(
      context,
      path,
      palette: widget.palette,
      title: tr('Cắt ảnh nền hồ sơ', 'Crop profile cover'),
      aspectRatio: 3.0,
    );
    if (cropped != null && mounted) {
      widget.controller.setProfileBannerPath(cropped);
      setState(() {});
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final c = widget.controller;
    final newName = _nameCtrl.text.trim();
    final newThought = _thoughtCtrl.text.trim();
    final newBio = _bioCtrl.text.trim();
    if (newName.isNotEmpty) {
      c.updateDisplayName(newName);
    }
    await c.updateCloudProfile(
      displayName: newName.isNotEmpty ? newName : null,
      bannerColor: _bannerColor,
      thought: newThought,
      bio: newBio,
    );
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr('Đã cập nhật hồ sơ Spy Jam.', 'Spy Jam profile updated.'),
          style: TextStyle(fontSize: 14),
        ),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final opaqueSurface = p.dialogSurface;
    final opaqueAvatarBg = p.surfaceElevated;
    final narrow = MediaQuery.sizeOf(context).width < 640;
    final selectedBannerColor =
        _parseHexColor(_bannerColor) ?? const Color(0xFF18181B);
    final handle = c.profileUsername.trim().isNotEmpty
        ? c.profileUsername.trim()
        : (c.authSession.displayName.trim().isNotEmpty
              ? c.authSession.displayName.trim().toLowerCase().replaceAll(
                  RegExp(r'\s+'),
                  '',
                )
              : 'spytify_user');
    final previewName = _nameCtrl.text.trim().isNotEmpty
        ? _nameCtrl.text.trim()
        : (c.authSession.displayName.trim().isNotEmpty
              ? c.authSession.displayName.trim()
              : tr('Khách', 'Guest'));
    final previewThought = _thoughtCtrl.text.trim().isNotEmpty
        ? _thoughtCtrl.text.trim()
        : handle;
    final previewBio = _bioCtrl.text.trim();

    InputDecoration fieldDeco(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 14, color: p.textMuted),
      filled: true,
      fillColor: p.surfaceElevated,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.accent),
      ),
    );

    return Dialog(
      backgroundColor: opaqueSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.borderStrong),
      ),
      child: SizedBox(
        width: 760,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 14, 14),
              child: Row(
                children: [
                  Icon(
                    Icons.person_outline_rounded,
                    size: 18,
                    color: p.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Sửa hồ sơ Spy Jam', 'Edit Spy Jam profile'),
                          style: spyDisplayStyle(p, size: 24),
                        ),
                        Text(
                          tr(
                            'Tùy chỉnh ảnh đại diện, ảnh nền, màu biểu ngữ và thông tin cá nhân',
                            'Change your picture, cover, banner color and details',
                          ),
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Đóng', 'Close'),
                    onPressed: () =>
                        Navigator.of(context, rootNavigator: true).pop(),
                    iconSize: 18,
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Flex(
                  direction: narrow ? Axis.vertical : Axis.horizontal,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      flex: narrow ? 0 : 11,
                      fit: narrow ? FlexFit.loose : FlexFit.tight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Tên hiển thị', 'Display name'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _nameCtrl,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(
                              fontSize: 14,
                              color: p.textPrimary,
                            ),
                            decoration: fieldDeco(
                              tr(
                                'Nhập tên hiển thị...',
                                'Enter display name...',
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            tr(
                              'Màu biểu ngữ (khi không dùng ảnh nền)',
                              'Banner color (when there is no cover)',
                            ),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: p.surfaceElevated,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: p.border),
                            ),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final hex in _bannerSwatches)
                                  InkWell(
                                    onTap: () =>
                                        setState(() => _bannerColor = hex),
                                    borderRadius: BorderRadius.circular(14),
                                    child: Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: _parseHexColor(hex),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color:
                                              _bannerColor.toUpperCase() ==
                                                  hex.toUpperCase()
                                              ? Colors.white
                                              : p.border,
                                          width:
                                              _bannerColor.toUpperCase() ==
                                                  hex.toUpperCase()
                                              ? 2
                                              : 1,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child:
                                          _bannerColor.toUpperCase() ==
                                              hex.toUpperCase()
                                          ? const Icon(
                                              Icons.check_rounded,
                                              size: 14,
                                              color: Colors.white,
                                            )
                                          : null,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            tr('Suy nghĩ / Trạng thái ngắn', 'Short status'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _thoughtCtrl,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(
                              fontSize: 14,
                              color: p.textPrimary,
                            ),
                            decoration: fieldDeco(
                              tr(
                                'Ví dụ: Just vibing...',
                                'For example: Just vibing...',
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            tr('Tiểu sử (Bio)', 'Bio'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _bioCtrl,
                            onChanged: (_) => setState(() {}),
                            maxLines: 3,
                            minLines: 3,
                            style: TextStyle(
                              fontSize: 14,
                              color: p.textPrimary,
                            ),
                            decoration: fieldDeco(
                              tr(
                                'Giới thiệu ngắn về bạn...',
                                'A short introduction...',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24, height: 24),
                    Flexible(
                      flex: narrow ? 0 : 9,
                      fit: narrow ? FlexFit.loose : FlexFit.tight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('XEM TRƯỚC HỒ SƠ', 'PROFILE PREVIEW'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: p.textMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            decoration: BoxDecoration(
                              color: p.surfaceElevated,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: p.border),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    SizedBox(
                                      height: 92,
                                      width: double.infinity,
                                      child: _mediaImage(
                                        c.profileBannerPath,
                                        fallback: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                selectedBannerColor,
                                                Color.lerp(
                                                  selectedBannerColor,
                                                  p.accent,
                                                  0.35,
                                                )!,
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 14,
                                      bottom: -30,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Container(
                                            width: 64,
                                            height: 64,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: opaqueAvatarBg,
                                              border: Border.all(
                                                color: p.surfaceElevated,
                                                width: 3.5,
                                              ),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            alignment: Alignment.center,
                                            child: _mediaImage(
                                              c.profileAvatarPath,
                                              circle: true,
                                              fallback: Text(
                                                previewName.isEmpty
                                                    ? '?'
                                                    : previewName[0]
                                                          .toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w800,
                                                  color: p.accent,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            right: 2,
                                            bottom: 2,
                                            child: Container(
                                              width: 12,
                                              height: 12,
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF10B981),
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: p.surfaceElevated,
                                                  width: 2,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Positioned(
                                      left: 88,
                                      bottom: -24,
                                      child: Container(
                                        constraints: const BoxConstraints(
                                          maxWidth: 180,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.surfaceElevated,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          border: Border.all(color: p.border),
                                        ),
                                        child: Text(
                                          previewThought,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    38,
                                    14,
                                    14,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        previewName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        handle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: p.textMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Divider(height: 1, color: p.border),
                                      const SizedBox(height: 10),
                                      Text(
                                        tr('Tiểu sử', 'Bio'),
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: p.textMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        previewBio.isEmpty
                                            ? tr(
                                                'Chưa có tiểu sử.',
                                                'No bio yet.',
                                              )
                                            : previewBio,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _pickAvatar,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.textPrimary,
                                  side: BorderSide(color: p.borderStrong),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.upload_rounded,
                                  size: 14,
                                ),
                                label: Text(
                                  tr('Đổi ảnh đại diện', 'Change picture'),
                                  style: TextStyle(fontSize: 13),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: _pickBanner,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.textPrimary,
                                  side: BorderSide(color: p.borderStrong),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                icon: const Icon(Icons.crop_rounded, size: 14),
                                label: Text(
                                  tr('Đổi ảnh nền', 'Change cover'),
                                  style: TextStyle(fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () =>
                              Navigator.of(context, rootNavigator: true).pop(),
                    child: Text(
                      tr('Hủy', 'Cancel'),
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.textPrimary,
                      foregroundColor: p.canvas,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                    ),
                    child: Text(
                      _saving
                          ? tr('Đang lưu...', 'Saving...')
                          : tr('Lưu thay đổi', 'Save changes'),
                      style: const TextStyle(
                        fontSize: 14,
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

Color? _parseHexColor(String value) {
  final hex = value.trim().replaceAll('#', '');
  final parsed = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
  return parsed == null ? null : Color(0xFF000000 | parsed);
}
