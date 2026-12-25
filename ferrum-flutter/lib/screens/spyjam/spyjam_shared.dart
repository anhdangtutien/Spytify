part of '../spyjam_screen.dart';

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
      const SnackBar(
        content: Text(
          'Không thể tải ảnh dán từ clipboard lên Cloud R2.',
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

Widget _buildSpyJamBannerImage(
  String? raw, {
  required Widget fallback,
}) {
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
  const menuWidth = 232.0;
  const estHeight = 320.0;
  final left = globalPosition.dx.clamp(
    8.0,
    (screenSize.width - menuWidth - 8.0).clamp(8.0, double.infinity),
  );
  final top = globalPosition.dy.clamp(
    8.0,
    (screenSize.height - estHeight - 8.0).clamp(8.0, double.infinity),
  );
  final canMod = !isSelf && controller.canModerateActiveServer();
  final bg = palette.isLight ? palette.dialogSurface : const Color(0xFF111214);
  final dividerColor = palette.isLight
      ? palette.border
      : Colors.white.withValues(alpha: 0.08);

  showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Đóng menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 110),
    pageBuilder: (dialogCtx, _, _) {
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
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          if (icon != null) ...[
                            Icon(icon, size: 15, color: fg),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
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

                return Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(10),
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
                            'Hồ sơ',
                            icon: Icons.person_outline_rounded,
                            onTap: () {
                              Navigator.of(dialogCtx).pop();
                              onOpenProfile();
                            },
                          ),
                        if (!isBot && !isSelf && onMessage != null)
                          menuItem(
                            'Nhắn tin',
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
                            'Mời vào phòng thoại',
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
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Đã gửi lời mời vào phòng thoại tới $displayName.',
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
                                        ? 'Âm Lượng Bot'
                                        : 'Âm Lượng Người Dùng',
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
                            'Tắt âm',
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
                                ? 'Tắt chia sẻ màn hình Bot'
                                : 'Yêu cầu Bot chia sẻ màn hình',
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
                              'Ngắt kết nối Bot',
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
                                'Đá khỏi phòng thoại',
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
                              'Đá khỏi máy chủ',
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
                          'Sao chép ID Người Dùng',
                          icon: Icons.badge_outlined,
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: id));
                            Navigator.of(dialogCtx).pop();
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Đã sao chép ID: $id',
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
                );
              },
            ),
          ),
        ],
      );
    },
  );
}
