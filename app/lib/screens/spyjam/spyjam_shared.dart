part of '../spyjam_screen.dart';

/// Vai trò trong server, viết đủ chữ. Máy chủ lưu là `chủ`, `mod`, `admin`.
String _roleName(String? role) => switch (role?.trim().toUpperCase()) {
  'CHỦ' => tr('Chủ server', 'Server owner'),
  'MOD' => 'Mod',
  'ADMIN' => 'Admin',
  _ => tr('Thành viên', 'Member'),
};

/// Giờ hiện cạnh tin nhắn: chỉ giờ trong hôm nay, có thêm ngày khi cũ hơn.
String _chatTime(DateTime? time) {
  if (time == null) return '';
  final t = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final clock = '${two(t.hour)}:${two(t.minute)}';
  final now = DateTime.now();
  if (t.year == now.year && t.month == now.month && t.day == now.day) {
    return clock;
  }
  return '$clock, ${two(t.day)}/${two(t.month)}/${t.year}';
}

/// Máy chủ trả giờ dạng ISO; nhãn có sẵn như "Vừa xong" thì giữ nguyên.
String _chatTimeLabel(String raw) {
  final time = DateTime.tryParse(raw);
  return time == null ? raw : _chatTime(time);
}

final Map<String, Uint8List> _spyJamAvatarDataUriCache = {};

final RegExp _chatImageUrlRegex = RegExp(
  r'https?://\S+\.(?:png|jpe?g|gif|webp|bmp)(?:\?\S*)?|https?://cdn\.spytify\.stream/\S+',
  caseSensitive: false,
);

String? _extractChatImageUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('🖼️ ')) {
    final candidate = trimmed.substring(3).trim();
    if (candidate.startsWith('http://') || candidate.startsWith('https://')) {
      return candidate;
    }
  }
  final match = _chatImageUrlRegex.firstMatch(trimmed);
  return match?.group(0);
}

Future<bool> _tryPasteClipboardImage(
  BuildContext context,
  FerrumController c, {
  required String scope,
  required void Function(String url) onUploaded,
}) async {
  try {
    final textData = await Clipboard.getData(Clipboard.kTextPlain);
    if (textData?.text != null && textData!.text!.trim().isNotEmpty) {
      return false;
    }
  } catch (_) {}
  final tempPath = await Win32Bridge.saveClipboardImageToTempFile();
  if (tempPath == null) return false;
  final cdnUrl = await c.uploadImageToR2(
    folder: 'chat',
    scope: scope,
    filePath: tempPath,
  );
  if (cdnUrl != null && cdnUrl.isNotEmpty) {
    onUploaded(cdnUrl);
    return true;
  }
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Không thể tải ảnh dán từ clipboard lên Cloud R2.',
            "Couldn't upload the pasted image to Cloud R2.",
          ),
          style: TextStyle(fontSize: 12),
        ),
        duration: Duration(seconds: 2),
      ),
    );
  }
  return true;
}

Color? _parseSpyJamHexColor(String? raw) {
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

Widget _buildSpyJamBannerImage(String? raw, {required Widget fallback}) {
  final src = raw?.trim() ?? '';
  if (src.isEmpty) return fallback;
  if (src.startsWith('http://') || src.startsWith('https://')) {
    return Image.network(
      src,
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
      cacheWidth: 1280,
    );
  }
  if (src.startsWith('data:image/')) {
    Uint8List? bytes = _spyJamAvatarDataUriCache[src];
    if (bytes == null) {
      final commaIdx = src.indexOf(',');
      if (commaIdx < 0 || commaIdx + 1 >= src.length) return fallback;
      try {
        bytes = base64Decode(src.substring(commaIdx + 1));
        if (_spyJamAvatarDataUriCache.length >= 128) {
          _spyJamAvatarDataUriCache.remove(
            _spyJamAvatarDataUriCache.keys.first,
          );
        }
        _spyJamAvatarDataUriCache[src] = bytes;
      } catch (_) {
        return fallback;
      }
    }
    return Image.memory(
      bytes,
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
      cacheWidth: 1280,
    );
  }
  final file = File(src);
  if (file.existsSync()) {
    return Image.file(
      file,
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
      cacheWidth: 1280,
    );
  }
  return fallback;
}

Widget _buildSpyJamAvatarImage(
  String? raw, {
  required double size,
  required Widget fallback,
}) {
  final src = raw?.trim() ?? '';
  if (src.isEmpty) return fallback;
  if (src.startsWith('http://') || src.startsWith('https://')) {
    return Image.network(
      src,
      width: size,
      height: size,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
      cacheWidth: (size * 3).round(),
    );
  }
  if (src.startsWith('data:image/')) {
    Uint8List? bytes = _spyJamAvatarDataUriCache[src];
    if (bytes == null) {
      final commaIdx = src.indexOf(',');
      if (commaIdx < 0 || commaIdx + 1 >= src.length) return fallback;
      try {
        bytes = base64Decode(src.substring(commaIdx + 1));
        if (_spyJamAvatarDataUriCache.length >= 128) {
          _spyJamAvatarDataUriCache.remove(
            _spyJamAvatarDataUriCache.keys.first,
          );
        }
        _spyJamAvatarDataUriCache[src] = bytes;
      } catch (_) {
        return fallback;
      }
    }
    return Image.memory(
      bytes,
      width: size,
      height: size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
      cacheWidth: (size * 3).round(),
    );
  }
  final file = File(src);
  if (file.existsSync()) {
    return Image.file(
      file,
      width: size,
      height: size,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
      cacheWidth: (size * 3).round(),
    );
  }
  return fallback;
}

Tooltip spyJamGlassTooltip({
  required SpyPalette palette,
  required String message,
  required Widget child,
  String? hint,
}) {
  final light = palette.isLight;
  final baseStyle = TextStyle(
    fontSize: 11.5,
    height: 1.35,
    fontWeight: FontWeight.w600,
    color: light ? const Color(0xFF0F172A) : const Color(0xFFF4F4F5),
  );
  final hintStyle = baseStyle.copyWith(
    fontSize: 10.5,
    fontWeight: FontWeight.w400,
    color: light ? const Color(0xFF64748B) : const Color(0xFFA1A1AA),
  );
  return Tooltip(
    richMessage: hint == null
        ? TextSpan(text: message, style: baseStyle)
        : TextSpan(
            children: [
              TextSpan(text: message, style: baseStyle),
              TextSpan(text: '\n$hint', style: hintStyle),
            ],
          ),
    waitDuration: const Duration(milliseconds: 160),
    showDuration: const Duration(seconds: 10),
    preferBelow: false,
    verticalOffset: 12,
    margin: const EdgeInsets.symmetric(horizontal: 10),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: palette.isGlass
          ? (light ? const Color(0xF2F8FBFF) : const Color(0xED0E0E14))
          : (light ? const Color(0xFFF8FAFC) : const Color(0xFF16161D)),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: light ? const Color(0x1A0F172A) : const Color(0x14FFFFFF),
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: light ? 0.16 : 0.5),
          blurRadius: 28,
          offset: const Offset(0, 12),
        ),
      ],
    ),
    child: child,
  );
}

void _showDiscordEntityContextMenu(
  BuildContext context, {
  required Offset globalPosition,
  required FerrumController controller,
  required SpyPalette palette,
  required String id,
  required String displayName,
  bool isBot = false,
  bool isSelf = false,
  bool inVoice = false,
  bool isStationBot = false,
  VoidCallback? onOpenProfile,
  VoidCallback? onMessage,
}) {
  final screenSize = MediaQuery.sizeOf(context);
  const menuWidth = 272.0;
  const estHeight = 380.0;
  final left = globalPosition.dx.clamp(
    8.0,
    (screenSize.width - menuWidth - 8.0).clamp(8.0, double.infinity),
  );
  final top = globalPosition.dy.clamp(
    8.0,
    (screenSize.height - estHeight - 8.0).clamp(8.0, double.infinity),
  );
  final canMod = !isSelf && controller.canModerateActiveServer();
  final bg = palette.dialogSurface;
  final dividerColor = palette.isLight
      ? palette.border
      : Colors.white.withValues(alpha: 0.08);

  showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Đóng menu', 'Close menu'),
    barrierColor: Colors.transparent,
    transitionDuration: kGrainRevealIn,
    transitionBuilder: (_, _, _, child) => child,
    pageBuilder: (dialogCtx, animation, _) {
      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: menuWidth,
            child: StatefulBuilder(
              builder: (ctx, setMenuState) {
                final vol = isBot
                    ? controller.radioBotVolume
                    : controller.peerVoiceVolumeFor(id);
                final muted = isBot
                    ? controller.radioBotMuted
                    : controller.isPeerMuted(id);
                final maxVol = isBot ? 1.0 : 2.0;
                final pct = (vol * 100).round();

                Widget menuItem(
                  String label, {
                  IconData? icon,
                  Color? color,
                  VoidCallback? onTap,
                  Widget? trailing,
                }) {
                  final fg = color ?? palette.textPrimary;
                  return InkWell(
                    onTap: onTap,
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          if (icon != null) ...[
                            Icon(icon, size: 20, color: fg),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: fg,
                              ),
                            ),
                          ),
                          ?trailing,
                        ],
                      ),
                    ),
                  );
                }

                return SpyGrainReveal(
                  animation: animation,
                  grain: palette.textPrimary,
                  front: palette.accent,
                  origin: Alignment.topLeft,
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: palette.borderStrong),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.65),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (onOpenProfile != null)
                            menuItem(
                              tr('Hồ sơ', 'Profile'),
                              icon: Icons.person_outline_rounded,
                              onTap: () {
                                Navigator.of(dialogCtx).pop();
                                onOpenProfile();
                              },
                            ),
                          if (!isBot && !isSelf && onMessage != null)
                            menuItem(
                              tr('Nhắn tin', 'Message'),
                              icon: Icons.chat_bubble_outline_rounded,
                              onTap: () {
                                Navigator.of(dialogCtx).pop();
                                onMessage();
                              },
                            ),
                          if (!isBot &&
                              !isSelf &&
                              !inVoice &&
                              controller.inVoiceCall)
                            menuItem(
                              tr('Mời vào phòng thoại', 'Invite to voice room'),
                              icon: Icons.person_add_alt_1_rounded,
                              onTap: () {
                                Navigator.of(dialogCtx).pop();
                                final target =
                                    controller.spyMembers
                                        .where((m) => m.id == id)
                                        .firstOrNull ??
                                    SpyJamMember(
                                      id: id,
                                      username: displayName
                                          .toLowerCase()
                                          .replaceAll(RegExp(r'\s+'), ''),
                                      displayName: displayName,
                                    );
                                unawaited(
                                  controller.sendVoiceInviteToMember(
                                    target,
                                    isVoice: true,
                                    channelName: controller.voiceRoomName,
                                  ),
                                );
                                ScaffoldMessenger.maybeOf(
                                  context,
                                )?.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      tr(
                                        'Đã gửi lời mời vào phòng thoại tới $displayName.',
                                        'Voice room invite sent to $displayName.',
                                      ),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                          if (!isSelf &&
                              (inVoice ||
                                  (isBot && controller.isRadioBotActive))) ...[
                            if (onOpenProfile != null ||
                                (!isBot && onMessage != null))
                              Divider(height: 10, color: dividerColor),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      isBot
                                          ? tr('Âm Lượng Bot', 'Bot volume')
                                          : tr(
                                              'Âm Lượng Người Dùng',
                                              'User volume',
                                            ),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: palette.textSecondary,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '$pct%',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: muted
                                          ? palette.danger
                                          : palette.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SliderTheme(
                              data: SliderTheme.of(ctx).copyWith(
                                trackHeight: 4,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 12,
                                ),
                              ),
                              child: Slider(
                                value: (muted ? 0.0 : vol).clamp(0.0, maxVol),
                                min: 0.0,
                                max: maxVol,
                                activeColor: palette.accent,
                                inactiveColor: Colors.white24,
                                onChanged: (v) {
                                  if (isBot) {
                                    controller.setRadioBotVolume(v);
                                  } else {
                                    controller.setPeerVoiceVolume(id, v);
                                  }
                                  setMenuState(() {});
                                },
                              ),
                            ),
                            menuItem(
                              tr('Tắt âm', 'Mute'),
                              onTap: () {
                                if (isBot) {
                                  controller.toggleRadioBotMute();
                                } else {
                                  controller.togglePeerMuted(id);
                                }
                                setMenuState(() {});
                              },
                              trailing: SizedBox(
                                width: 18,
                                height: 18,
                                child: Checkbox(
                                  value: muted,
                                  activeColor: palette.accent,
                                  onChanged: (_) {
                                    if (isBot) {
                                      controller.toggleRadioBotMute();
                                    } else {
                                      controller.togglePeerMuted(id);
                                    }
                                    setMenuState(() {});
                                  },
                                ),
                              ),
                            ),
                          ],
                          if (isBot && controller.isRadioBotActive)
                            menuItem(
                              controller.radioBotScreenSharing
                                  ? tr(
                                      'Tắt chia sẻ màn hình Bot',
                                      'Stop bot screen share',
                                    )
                                  : tr(
                                      'Yêu cầu Bot chia sẻ màn hình',
                                      'Ask the bot to share its screen',
                                    ),
                              icon: controller.radioBotScreenSharing
                                  ? Icons.stop_screen_share_outlined
                                  : Icons.screen_share_outlined,
                              onTap: () {
                                Navigator.of(dialogCtx).pop();
                                controller.toggleRadioBotScreenShare();
                              },
                            ),
                          if (canMod) ...[
                            if ((isBot &&
                                    !isStationBot &&
                                    controller.isRadioBotActive) ||
                                !isBot)
                              Divider(height: 10, color: dividerColor),
                            if (isBot &&
                                !isStationBot &&
                                controller.isRadioBotActive)
                              menuItem(
                                tr('Ngắt kết nối Bot', 'Disconnect bot'),
                                icon: Icons.power_settings_new_rounded,
                                color: const Color(0xFFF87171),
                                onTap: () {
                                  Navigator.of(dialogCtx).pop();
                                  controller.stopRadioBot();
                                },
                              )
                            else if (!isBot) ...[
                              if (inVoice)
                                menuItem(
                                  tr(
                                    'Đá khỏi phòng thoại',
                                    'Remove from voice room',
                                  ),
                                  icon: Icons.voice_over_off_rounded,
                                  color: const Color(0xFFF87171),
                                  onTap: () {
                                    Navigator.of(dialogCtx).pop();
                                    controller.kickMemberFromVoice(
                                      id,
                                      displayName,
                                    );
                                  },
                                ),
                              menuItem(
                                tr('Đá khỏi máy chủ', 'Kick from server'),
                                icon: Icons.person_remove_rounded,
                                color: const Color(0xFFF87171),
                                onTap: () {
                                  Navigator.of(dialogCtx).pop();
                                  controller.kickMemberFromServer(
                                    id,
                                    displayName,
                                  );
                                },
                              ),
                            ],
                          ],
                          Divider(height: 10, color: dividerColor),
                          menuItem(
                            tr('Sao chép ID Người Dùng', 'Copy user ID'),
                            icon: Icons.badge_outlined,
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: id));
                              Navigator.of(dialogCtx).pop();
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    tr('Đã sao chép ID: $id', 'ID copied: $id'),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

const Color _onlineColor = Color(0xFF10B981);

Color _presenceDotColor(String status) => switch (status) {
  'idle' => const Color(0xFFF59E0B),
  'dnd' => const Color(0xFFEF4444),
  'invisible' => const Color(0xFF6B7280),
  _ => _onlineColor,
};

/// Ảnh đại diện tròn, kèm chấm trạng thái khi có [status].
class _SpyAvatar extends StatelessWidget {
  const _SpyAvatar({
    required this.palette,
    required this.name,
    this.url,
    this.size = 44,
    this.status,
    this.icon,
    this.dimmed = false,
    this.ringColor,
  });

  final SpyPalette palette;
  final String name;
  final String? url;
  final double size;
  final String? status;
  final IconData? icon;

  /// Người ngoại tuyến hiện mờ hơn.
  final bool dimmed;
  final Color? ringColor;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final clean = name.trim().replaceFirst('@', '');
    final fallback = Center(
      child: icon != null
          ? Icon(icon, size: size * 0.5, color: p.textPrimary)
          : Text(
              clean.isEmpty ? '?' : clean.characters.first.toUpperCase(),
              style: TextStyle(
                fontSize: size * 0.4,
                height: 1.1,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
    );
    final ring = ringColor;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Container(
              padding: EdgeInsets.all(ring == null ? 0 : 3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: ring == null
                    ? null
                    : Border.all(color: ring, width: 2.5),
              ),
              child: Opacity(
                opacity: dimmed ? 0.55 : 1,
                child: ClipOval(
                  child: ColoredBox(
                    color: Color.lerp(p.canvas, p.textPrimary, 0.16)!,
                    child: _buildSpyJamAvatarImage(
                      url,
                      size: size,
                      fallback: fallback,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (status != null)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: math.max(10, size * 0.3),
                height: math.max(10, size * 0.3),
                decoration: BoxDecoration(
                  color: _presenceDotColor(status!),
                  shape: BoxShape.circle,
                  border: Border.all(color: p.canvas, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Nút biểu tượng tròn dùng chung trong Spy Jam.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
    this.filled = true,
    this.accent = false,
    this.color,
  });

  static const double size = 44;

  final SpyPalette palette;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool selected;
  final bool filled;
  final bool accent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final background = accent
        ? p.accent
        : selected
        ? p.textPrimary
        : (filled ? p.surfaceElevated : Colors.transparent);
    final foreground =
        color ??
        (accent
            ? p.onAccent
            : selected
            ? p.canvas
            : p.textPrimary);
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      padding: EdgeInsets.zero,
      iconSize: size * 0.48,
      constraints: const BoxConstraints.tightFor(width: size, height: size),
      style: IconButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        disabledBackgroundColor: background,
        shape: const CircleBorder(),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, color: foreground),
    );
  }
}

/// Khung kính quanh ô nhập, dùng cho tin nhắn và tìm bạn.
class _GlassField extends StatelessWidget {
  const _GlassField({
    required this.controller,
    required this.palette,
    required this.child,
    this.height = 60,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: SpyGlass(
        palette: palette,
        blurEnabled: !controller.profile.lowPowerEffects,
        radius: height / 2,
        rim: 5,
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

InputDecoration _bareInput(SpyPalette p, String hint) => InputDecoration(
  hintText: hint,
  hintMaxLines: 1,
  hintStyle: TextStyle(fontSize: 16, color: p.textMuted),
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  filled: false,
  isDense: true,
  contentPadding: EdgeInsets.zero,
);

/// Tìm bài một người đang nghe rồi phát ngay. Không đồng bộ vị trí phát.
Future<void> _listenAlong(
  BuildContext context,
  FerrumController c,
  String listening,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final previousFilter = c.searchFilter;
  await c.search(listening, filter: 'all');
  final results = c.searchResults;
  c.searchFilter = previousFilter;
  if (results.isEmpty) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Không tìm thấy bài "$listening".',
            'Couldn\'t find "$listening".',
          ),
        ),
      ),
    );
    return;
  }
  await c.playTrackFromSearch(results.first, searchPool: results);
}
