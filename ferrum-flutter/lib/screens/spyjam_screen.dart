import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';
import 'package:spytify_ferrum/services/youtube_video_resolver.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/library_db.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/hover_impact.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spyjam_dialogs.dart';
import 'package:webview_windows/webview_windows.dart';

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

class SpyJamScreen extends StatefulWidget {
  const SpyJamScreen({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SpyJamScreen> createState() => _SpyJamScreenState();
}

class _SpyJamLoadingView extends StatefulWidget {
  const _SpyJamLoadingView({required this.palette});

  final SpyPalette palette;

  @override
  State<_SpyJamLoadingView> createState() => _SpyJamLoadingViewState();
}

class _SpyJamLoadingViewState extends State<_SpyJamLoadingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return ColoredBox(
      color: p.background,
      child: Center(
        child: AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (_, _) {
            final t = Curves.easeInOut.transform(_pulseCtrl.value);
            final scale = 0.96 + (0.06 * t);
            final glowAlpha = 0.18 + (0.18 * t);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.42),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: p.accent.withValues(alpha: glowAlpha),
                          blurRadius: 28 + (10 * t),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: SpyIcon('spytify_mark', size: 34, color: p.accent),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Spy Jam',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: p.textPrimary,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SpyJamScreenState extends State<SpyJamScreen> {
  final TextEditingController _msgCtrl = TextEditingController();
  SpyJamMessageDto? _replyingTo;
  bool _showFriends = false;
  bool _showMembers = true;
  bool _viewingVoiceStage = false;
  bool _watchPartyOpen = false;
  bool _screenSharing = false;
  bool _deafened = false;
  bool _cameraOn = false;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    if ((!c.rustReady || c.authSession.authenticated) &&
        !c.spyJamLoaded &&
        !c.spyJamLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            (!c.rustReady || c.authSession.authenticated) &&
            !c.spyJamLoaded &&
            !c.spyJamLoading) {
          c.loadSpyJam();
        }
      });
    }
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    final reply = _replyingTo;
    _msgCtrl.clear();
    setState(() => _replyingTo = null);
    await widget.controller.sendSpyJamMessage(
      text,
      replyToId: reply?.id,
      replyPreview: reply?.body,
    );
  }

  void _notAvailable(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildLoginRequiredGate(
    BuildContext context,
    FerrumController c,
    SpyPalette p,
  ) {
    return ColoredBox(
      color: p.background,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: p.accent.withValues(alpha: 0.42),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: p.accent.withValues(alpha: 0.22),
                        blurRadius: 28,
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: SpyIcon('spytify_mark', size: 34, color: p.accent),
                ),
                const SizedBox(height: 18),
                Text(
                  'Đăng nhập để sử dụng Spy Jam',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Kết nối cộng đồng nghe nhạc, trò chuyện, kết bạn và tham gia phòng thoại thời gian thực bằng tài khoản Spytify của bạn.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () async {
                    await showAuthModal(context, c);
                    if (mounted &&
                        c.authSession.authenticated &&
                        !c.spyJamLoaded &&
                        !c.spyJamLoading) {
                      unawaited(c.loadSpyJam());
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 12,
                    ),
                  ),
                  icon: const Icon(Icons.login_rounded, size: 17),
                  label: const Text(
                    'Đăng nhập / Đăng ký',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    if (c.rustReady && !c.authSession.authenticated) {
      return _buildLoginRequiredGate(context, c, p);
    }
    if (c.spyJamLoading || (c.rustReady && !c.spyJamLoaded)) {
      return _SpyJamLoadingView(palette: p);
    }
    final server = c.spyServers.isEmpty
        ? null
        : c.spyServers.firstWhere(
            (s) => s.id == c.activeServerId,
            orElse: () => c.spyServers.first,
          );
    final channel = c.spyChannels.isEmpty
        ? null
        : c.spyChannels.firstWhere(
            (ch) => ch.id == c.activeChannelId,
            orElse: () => c.spyChannels.first,
          );

    final effectiveShowFriends = _showFriends || server == null;

    return Stack(
      children: [
        Column(
          children: [
            Container(
              height: 28,
              alignment: Alignment.center,
              child: effectiveShowFriends
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SpyIcon(
                          'spytify_mark',
                          size: 14,
                          color: p.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Bạn bè',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (server.iconUrl != null &&
                            (server.iconUrl!.trim().startsWith('http://') ||
                                server.iconUrl!.trim().startsWith('https://') ||
                                server.iconUrl!
                                    .trim()
                                    .startsWith('data:image/')))
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: _buildSpyJamAvatarImage(
                              server.iconUrl,
                              size: 16,
                              fallback: Text(
                                server.iconText,
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          )
                        else if (server.iconText.trim().toLowerCase() ==
                                'spy_logo' ||
                            server.iconText.trim().toLowerCase() ==
                                'spytify_mark')
                          SpyIcon(
                            'spytify_mark',
                            size: 15,
                            color: p.textPrimary,
                          )
                        else
                          Text(
                            server.iconText,
                            style: const TextStyle(fontSize: 11),
                          ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            server.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '·',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '#${(c.inVoiceCall && _viewingVoiceStage) ? c.voiceRoomName : (channel?.name ?? 'general')}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            Expanded(
              child: Row(
                children: [
                  _ServerRail(
                    controller: c,
                    palette: p,
                    showFriends: effectiveShowFriends,
                    onToggleFriends: () => setState(() {
                      _showFriends = c.spyServers.isEmpty
                          ? true
                          : !_showFriends;
                    }),
                    onSelectServer: (id) {
                      setState(() {
                        _showFriends = false;
                        _viewingVoiceStage = false;
                      });
                      c.selectServer(id);
                    },
                  ),
                  if (effectiveShowFriends)
                    Expanded(
                      child: _FriendsView(controller: c, palette: p),
                    )
                  else ...[
                    _ChannelSidebar(
                      controller: c,
                      palette: p,
                      server: server,
                      screenSharing: _screenSharing,
                      onSelectTextChannel: (id) {
                        setState(() => _viewingVoiceStage = false);
                        c.selectChannel(id);
                      },
                      onSelectVoiceChannel: (name) {
                        c.joinVoiceRoom(name);
                        setState(() => _viewingVoiceStage = true);
                      },
                      onUnavailable: (msg) => _notAvailable(context, msg),
                      onOpenSettings: () {
                        showSpyJamServerSettingsDialog(
                          context,
                          c,
                          p,
                          serverId: server.id,
                        );
                      },
                    ),
                    Expanded(
                      child: _ChatPane(
                        controller: c,
                        palette: p,
                        serverName: server.name,
                        channel: channel,
                        msgCtrl: _msgCtrl,
                        replyingTo: _replyingTo,
                        showMembers: _showMembers,
                        viewingVoiceStage: c.inVoiceCall && _viewingVoiceStage,
                        watchPartyOpen: _watchPartyOpen,
                        screenSharing: _screenSharing,
                        deafened: _deafened,
                        cameraOn: _cameraOn,
                        onReply: (m) => setState(() => _replyingTo = m),
                        onCancelReply: () => setState(() => _replyingTo = null),
                        onSend: _send,
                        onToggleMembers: () =>
                            setState(() => _showMembers = !_showMembers),
                        onToggleWatchParty: () =>
                            setState(() => _watchPartyOpen = !_watchPartyOpen),
                        onToggleScreenShare: () async {
                          if (_screenSharing) {
                            setState(() => _screenSharing = false);
                            return;
                          }
                          final started = await showScreenSharePickerDialog(
                            context,
                            c,
                            p,
                          );
                          if (started && mounted) {
                            setState(() => _screenSharing = true);
                          }
                        },
                        onToggleDeafen: () {
                          final next = !_deafened;
                          setState(() => _deafened = next);
                          c.setRadioBotMuted(next);
                        },
                        onToggleCamera: () =>
                            setState(() => _cameraOn = !_cameraOn),
                        onOpenVoiceStage: () =>
                            setState(() => _viewingVoiceStage = true),
                        onMinimizeVoiceStage: () =>
                            setState(() => _viewingVoiceStage = false),
                        onUnavailable: (msg) => _notAvailable(context, msg),
                      ),
                    ),
                    if (_showMembers)
                      _MemberSidebar(
                        controller: c,
                        palette: p,
                        serverName: server.name,
                        onClose: () => setState(() => _showMembers = false),
                        onMessageMember: (name) =>
                            setState(() => _showFriends = true),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
        Positioned(
          left: 8,
          bottom: 8,
          width: 272,
          child: _VoiceProfileCard(controller: c, palette: p),
        ),
      ],
    );
  }
}

class _ServerRail extends StatelessWidget {
  const _ServerRail({
    required this.controller,
    required this.palette,
    required this.showFriends,
    required this.onToggleFriends,
    required this.onSelectServer,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final bool showFriends;
  final VoidCallback onToggleFriends;
  final ValueChanged<String> onSelectServer;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final glass = p.isGlass;
    return SizedBox(
      width: 72,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 68),
        child: Container(
          decoration: BoxDecoration(
            color: glass
                ? null
                : (p.isLight
                      ? p.surface.withValues(alpha: 0.75)
                      : const Color(0xFF080808)),
            gradient: glass
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: p.isLight
                        ? const [Color(0xF2FFFFFF), Color(0xD9F4F7FF)]
                        : const [Color(0xF214141C), Color(0xE60A0A0F)],
                  )
                : null,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: glass
                  ? (p.isLight ? Colors.white : const Color(0x14FFFFFF))
                  : p.border,
            ),
            boxShadow: glass
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.38),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                    ),
                  ]
                : null,
          ),
          child: Column(
            children: [
              SizedBox(
                height: 54,
                width: double.infinity,
                child: Center(
                  child: spyJamGlassTooltip(
                    palette: p,
                    message:
                        'Spy Jam - Bạn bè & Tin nhắn trực tiếp (Friends & DMs)',
                    hint: 'Bạn bè & tin nhắn trực tiếp',
                    child: SpyHoverImpact(
                      scale: 1.04,
                      glowColor: p.accent,
                      glowAlpha: 0.1,
                      glowBlur: 8,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        key: const ValueKey('spyjam-toggle-friends'),
                        onTap: onToggleFriends,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: showFriends
                                ? p.accent.withValues(alpha: 0.16)
                                : p.surfaceElevated,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: showFriends ? p.accent : p.border,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: SpyIcon(
                            'spytify_mark',
                            size: 22,
                            color: showFriends ? p.accent : p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Container(width: 28, height: 1, color: p.border),
              Expanded(
                child: ReorderableListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  buildDefaultDragHandles: false,
                  itemCount: c.spyServers.length,
                  onReorderItem: (oldIndex, newIndex) =>
                      c.reorderSpyJamServers(
                        oldIndex,
                        newIndex > oldIndex ? newIndex + 1 : newIndex,
                      ),
                  proxyDecorator: (child, index, animation) {
                    return Material(
                      color: Colors.transparent,
                      elevation: 0,
                      child: Transform.scale(scale: 1.06, child: child),
                    );
                  },
                  itemBuilder: (context, idx) {
                    final srv = c.spyServers[idx];
                    return ReorderableDragStartListener(
                      key: ValueKey('srv-drag-${srv.id}'),
                      index: idx,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _ServerButton(
                          controller: c,
                          palette: p,
                          server: srv,
                          showFriends: showFriends,
                          onSelect: () => onSelectServer(srv.id),
                        ),
                      ),
                    );
                  },
                  footer: SizedBox(
                    height: 44,
                    width: double.infinity,
                    child: Center(
                      child: spyJamGlassTooltip(
                        palette: p,
                        message: 'Tạo Server Spy Jam mới',
                        hint: 'Chuột phải để tùy chọn',
                        child: SpyHoverImpact(
                          scale: 1.04,
                          glowColor: p.accent,
                          glowAlpha: 0.1,
                          glowBlur: 8,
                          borderRadius: BorderRadius.circular(20),
                          child: InkWell(
                            key: const ValueKey('spyjam-create-server'),
                            onTap: () {
                              showCreateSpyJamServerDialog(context, c, p);
                            },
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: p.surfaceElevated,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: p.border),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.add_rounded,
                                size: 20,
                                color: p.textMuted,
                              ),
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
      ),
    );
  }
}

class _ServerButton extends StatefulWidget {
  const _ServerButton({
    required this.controller,
    required this.palette,
    required this.server,
    required this.showFriends,
    required this.onSelect,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final SpyJamServerDto server;
  final bool showFriends;
  final VoidCallback onSelect;

  @override
  State<_ServerButton> createState() => _ServerButtonState();
}

class _ServerButtonState extends State<_ServerButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final server = widget.server;
    final active =
        !widget.showFriends && server.id == widget.controller.activeServerId;
    final hovered = _hovered;
    final rawUrl = server.iconUrl?.trim() ?? '';
    String? effectiveIconUrl =
        (rawUrl.startsWith('http://') ||
            rawUrl.startsWith('https://') ||
            rawUrl.startsWith('data:image/'))
        ? rawUrl
        : null;
    final isOfficial = server.id == 'srv_spytify_official';
    if (effectiveIconUrl == null && isOfficial) {
      final corpMember = widget.controller.spyMembers
          .where(
            (m) =>
                m.username.toLowerCase() == 'spytifycorp' &&
                m.avatarUrl != null &&
                m.avatarUrl!.isNotEmpty,
          )
          .firstOrNull;
      effectiveIconUrl = corpMember?.avatarUrl;
    }
    final iconTextLower = server.iconText.trim().toLowerCase();
    final isBrandMark =
        isOfficial ||
        iconTextLower == 'spy_logo' ||
        iconTextLower == 'spytify_mark';
    final fallbackIcon = isBrandMark
        ? SpyIcon(
            'spytify_mark',
            size: 22,
            color: active || hovered ? p.accent : p.textPrimary,
          )
        : Text(
            server.iconText,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: active || hovered ? p.accent : p.textPrimary,
            ),
          );
    return spyJamGlassTooltip(
      palette: p,
      message: server.name,
      hint: 'Chuột phải để tắt tiếng / tùy chọn',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelect,
          child: SizedBox(
            height: 44,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 0,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    width: 3.5,
                    height: active ? 26 : (hovered ? 14 : 0),
                    decoration: BoxDecoration(
                      color: active || hovered ? p.accent : Colors.transparent,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(4),
                      ),
                      boxShadow: active || hovered
                          ? [
                              BoxShadow(
                                color: p.accent.withValues(alpha: 0.5),
                                blurRadius: 6,
                              ),
                            ]
                          : null,
                    ),
                  ),
                ),
                AnimatedScale(
                  scale: hovered && !active ? 1.06 : 1.0,
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: active
                          ? p.accent.withValues(alpha: 0.16)
                          : (hovered
                                ? p.accent.withValues(alpha: 0.10)
                                : p.surfaceElevated),
                      borderRadius: BorderRadius.circular(
                        active || hovered ? 12 : 20,
                      ),
                      border: Border.all(
                        color: active
                            ? p.accent
                            : (hovered
                                  ? p.accent.withValues(alpha: 0.55)
                                  : p.border),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: effectiveIconUrl != null
                        ? _buildSpyJamAvatarImage(
                            effectiveIconUrl,
                            size: 40,
                            fallback: fallbackIcon,
                          )
                        : fallbackIcon,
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

class _ChannelSidebar extends StatelessWidget {
  const _ChannelSidebar({
    required this.controller,
    required this.palette,
    required this.server,
    required this.screenSharing,
    required this.onSelectTextChannel,
    required this.onSelectVoiceChannel,
    required this.onUnavailable,
    required this.onOpenSettings,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final SpyJamServerDto? server;
  final bool screenSharing;
  final ValueChanged<String> onSelectTextChannel;
  final ValueChanged<String> onSelectVoiceChannel;
  final ValueChanged<String> onUnavailable;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final textChannels = c.spyChannels
        .where((ch) => ch.kind != 'voice')
        .toList();
    final voiceChannels = c.spyChannels
        .where((ch) => ch.kind == 'voice')
        .toList();
    final description =
        (server != null &&
            (c.spyServerDescriptions[server!.id]?.isNotEmpty ?? false))
        ? c.spyServerDescriptions[server!.id]!
        : ((server?.description?.isNotEmpty ?? false)
              ? server!.description!
              : 'Cùng nhau nghe nhạc và trò chuyện.');

    return ClipRRect(
      borderRadius: const BorderRadius.only(topLeft: Radius.circular(16)),
      child: Container(
        width: 224,
        decoration: BoxDecoration(
          color: p.isGlass
              ? p.surface.withValues(alpha: 0.55)
              : (p.isLight
                    ? p.surface.withValues(alpha: 0.55)
                    : const Color(0xFF080808)),
          border: Border(right: BorderSide(color: p.border)),
        ),
        child: Column(
          children: [
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          server?.name ?? 'Spy Jam',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  _MiniIcon(
                    palette: p,
                    icon: Icons.person_add_alt_1_rounded,
                    tooltip: 'Mời vào server',
                    onTap: () => showSpyJamInviteDialog(
                      context,
                      c,
                      p,
                      isVoice: false,
                      channelName: server?.name ?? 'Spy Jam',
                    ),
                  ),
                  _MiniIcon(
                    palette: p,
                    icon: Icons.settings_outlined,
                    tooltip: 'Cài đặt máy chủ & Quản lý thành viên',
                    onTap: onOpenSettings,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 68),
                children: [
                  _ChannelGroupHeader(
                    palette: p,
                    label: 'KÊNH TRÒ CHUYỆN',
                    onAdd: () =>
                        _showCreateChannelDialog(context, c, p, kind: 'text'),
                    addTooltip: 'Thêm kênh chat mới',
                  ),
                  for (final ch in textChannels)
                    _ChannelRow(
                      palette: p,
                      name: ch.name,
                      icon: Icons.tag_rounded,
                      selected: ch.id == c.activeChannelId,
                      onTap: () => onSelectTextChannel(ch.id),
                    ),
                  const SizedBox(height: 16),
                  _ChannelGroupHeader(
                    palette: p,
                    label: 'KÊNH ĐÀM THOẠI',
                    onAdd: () =>
                        _showCreateChannelDialog(context, c, p, kind: 'voice'),
                    addTooltip: 'Thêm phòng thoại mới',
                  ),
                  for (final ch in voiceChannels) ...[
                    Builder(
                      builder: (context) {
                        final meta = c.channelMetaFor(
                          server?.id ?? ch.serverId,
                          ch,
                        );
                        final isRadio = meta?.isRadio ?? false;
                        final inThisRoom =
                            c.inVoiceCall && c.voiceRoomName == ch.name;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _ChannelRow(
                              palette: p,
                              name: ch.name,
                              icon: isRadio
                                  ? Icons.sensors_rounded
                                  : Icons.volume_up_rounded,
                              selected: inThisRoom,
                              activeDot: inThisRoom || isRadio,
                              onTap: () {
                                if (isRadio) {
                                  unawaited(c.tuneIntoRadioChannel(ch));
                                }
                                onSelectVoiceChannel(ch.name);
                              },
                            ),
                            if (isRadio && meta != null)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  1,
                                  8,
                                  5,
                                ),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onSecondaryTapDown: (d) =>
                                      _showDiscordEntityContextMenu(
                                        context,
                                        globalPosition: d.globalPosition,
                                        controller: c,
                                        palette: p,
                                        id: meta.djBotId ?? ch.id,
                                        displayName: meta.resolvedBotName,
                                        isBot: true,
                                        inVoice: true,
                                        isStationBot: true,
                                      ),
                                  child: InkWell(
                                    onTap: () {
                                      unawaited(c.tuneIntoRadioChannel(ch));
                                      onSelectVoiceChannel(ch.name);
                                    },
                                    borderRadius: BorderRadius.circular(6),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 20,
                                          height: 20,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: p.surfaceElevated,
                                            border: Border.all(
                                              color: const Color(0xFF10B981),
                                              width: 1.5,
                                            ),
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          alignment: Alignment.center,
                                          child: ClipOval(
                                            child: SizedBox.expand(
                                              child: _buildSpyJamAvatarImage(
                                                meta.botAvatar,
                                                size: 20,
                                                fallback: Center(
                                                  child: Icon(
                                                    Icons.music_note_rounded,
                                                    size: 11,
                                                    color: p.accent,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 7),
                                        Flexible(
                                          child: Text(
                                            meta.resolvedBotName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFF10B981),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 5,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: p.isLight
                                                ? p.surfaceElevated
                                                : const Color(0xFF1E222E),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            border: Border.all(color: p.border),
                                          ),
                                          child: Text(
                                            'DJ',
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.4,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const Spacer(),
                                        Tooltip(
                                          message: 'Chỉnh sửa trạm Radio',
                                          child: InkWell(
                                            onTap: () =>
                                                _showEditRadioStationDialog(
                                                  context,
                                                  c,
                                                  p,
                                                  serverId:
                                                      server?.id ?? ch.serverId,
                                                  channel: ch,
                                                  meta: meta,
                                                ),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            child: Padding(
                                              padding: const EdgeInsets.all(2),
                                              child: Icon(
                                                Icons.tune_rounded,
                                                size: 13,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    if (!c.activeRadioIsStation &&
                        c.activeRadioStreamUrl != null &&
                        c.activeRadioStreamUrl!.isNotEmpty &&
                        c.activeRadioVoiceRoomName == ch.name)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(26, 0, 8, 6),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onSecondaryTapDown: (d) =>
                              _showDiscordEntityContextMenu(
                                context,
                                globalPosition: d.globalPosition,
                                controller: c,
                                palette: p,
                                id: 'bot_rhythm',
                                displayName: c.activeRadioBotName ?? 'Rhythm',
                                isBot: true,
                                inVoice: true,
                                isStationBot: false,
                              ),
                          child: Row(
                            children: [
                              Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF10B981).withValues(
                                    alpha: 0.18,
                                  ),
                                  border: Border.all(
                                    color: const Color(0xFF10B981),
                                    width: 1.2,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.music_note_rounded,
                                  size: 10,
                                  color: Color(0xFF34D399),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  c.activeRadioBotName ?? 'Rhythm',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF34D399),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981).withValues(
                                    alpha: 0.16,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'BOT',
                                  style: TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF34D399),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (c.inVoiceCall && c.voiceRoomName == ch.name)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(26, 2, 8, 6),
                        child: Row(
                          children: [
                            ClipOval(
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: _buildSpyJamAvatarImage(
                                  c.profileAvatarPath,
                                  size: 16,
                                  fallback: ColoredBox(
                                    color: p.accent.withValues(alpha: 0.2),
                                    child: Center(
                                      child: Text(
                                        (c.authSession.displayName
                                                    .trim()
                                                    .isNotEmpty
                                                ? c.authSession.displayName
                                                      .trim()
                                                : 'Khách')
                                            .substring(0, 1)
                                            .toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.accent,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${c.authSession.displayName.trim().isNotEmpty ? c.authSession.displayName.trim() : 'Khách'} (Bạn)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (screenSharing) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDC2626),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'LIVE',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
            if (c.inVoiceCall)
              Container(
                margin: const EdgeInsets.fromLTRB(8, 0, 8, 68),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.isLight ? p.surface : const Color(0xFF101016),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => onSelectVoiceChannel(c.voiceRoomName),
                            borderRadius: BorderRadius.circular(8),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.signal_cellular_alt_rounded,
                                  size: 14,
                                  color: p.success,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              'ĐÃ NỐI THOẠI',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 0.2,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '18ms',
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              color: p.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                      Text(
                                        c.voiceRoomName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => c.toggleVoiceCall(),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: p.danger.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: p.danger.withValues(alpha: 0.4),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.call_end_rounded,
                              size: 14,
                              color: p.danger,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: c.toggleMicMute,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              minimumSize: Size.zero,
                              side: BorderSide(color: p.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: Icon(
                              c.micMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_none_rounded,
                              size: 15,
                              color: c.micMuted ? p.danger : p.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                showVoiceVideoSettingsDialog(context, c, p),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              minimumSize: Size.zero,
                              side: BorderSide(color: p.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: Icon(
                              Icons.headphones_rounded,
                              size: 15,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                showVoiceVideoSettingsDialog(context, c, p),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              minimumSize: Size.zero,
                              side: BorderSide(color: p.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: Icon(
                              Icons.settings_outlined,
                              size: 15,
                              color: p.textSecondary,
                            ),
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
    );
  }
}

class _ChannelGroupHeader extends StatelessWidget {
  const _ChannelGroupHeader({
    required this.palette,
    required this.label,
    required this.onAdd,
    required this.addTooltip,
  });

  final SpyPalette palette;
  final String label;
  final VoidCallback onAdd;
  final String addTooltip;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 0, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                color: palette.textMuted,
              ),
            ),
          ),
          SizedBox(
            width: 20,
            height: 20,
            child: IconButton(
              tooltip: addTooltip,
              padding: EdgeInsets.zero,
              iconSize: 13,
              color: palette.textMuted,
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({
    required this.palette,
    required this.name,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.activeDot = false,
  });

  final SpyPalette palette;
  final String name;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final bool activeDot;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: SpyHoverImpact(
        scale: 1.015,
        glowColor: p.accent,
        glowAlpha: 0.08,
        glowBlur: 7,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? (p.isLight ? p.surfaceElevated : const Color(0xFF151520))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(icon, size: 13, color: activeDot ? p.success : p.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? p.textPrimary : p.textSecondary,
                    ),
                  ),
                ),
                if (activeDot)
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: p.success,
                      shape: BoxShape.circle,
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

    return Container(
      color: p.isGlass
          ? p.background
          : (p.isLight ? p.background : const Color(0xFF0A0A0F)),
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
                Text(
                  '# $name',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Text('|', style: TextStyle(color: p.textMuted)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    topic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                ),
                _MiniIcon(
                  palette: p,
                  icon: Icons.push_pin_outlined,
                  tooltip: 'Tin nhắn đã ghim',
                  selected: c.pinnedMessageIds.isNotEmpty,
                  onTap: () => _showPinnedMessagesDialog(context, c, p),
                ),
                const SizedBox(width: 6),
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
                c.spyMessages.isEmpty
                    ? Center(
                        child: c.spyMessagesLoading
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: p.accent,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    'Đang tải tin nhắn...',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              )
                            : Text(
                                c.spyServers.isEmpty
                                    ? 'Chưa có máy chủ Spy Jam nào từ Supabase. Đăng nhập hoặc bấm "+" để tạo máy chủ.'
                                    : 'Chưa có tin nhắn nào trong kênh này.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: p.textSecondary,
                                ),
                              ),
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                        itemCount: c.spyMessages.length,
                        itemBuilder: (context, idx) {
                          final m = c.spyMessages[idx];
                          final senderLower = m.senderName.trim().toLowerCase();
                          final matched = c.spyMembers.where(
                            (mem) =>
                                mem.displayName.trim().toLowerCase() ==
                                    senderLower ||
                                mem.username.trim().toLowerCase() ==
                                    senderLower,
                          ).firstOrNull;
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
                      child: SpyHoverImpact(
                        scale: 1.05,
                        glowColor: p.accent,
                        glowAlpha: 0.28,
                        glowBlur: 14,
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          onTap: () => _jumpToLatest(animate: true),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: p.surfaceElevated.withValues(alpha: 0.96),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: p.accent.withValues(alpha: 0.45),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.4),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Nhảy đến hiện tại',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Icon(
                                  Icons.arrow_downward_rounded,
                                  size: 14,
                                  color: p.accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (replyingTo != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              color: p.surfaceElevated,
              child: Row(
                children: [
                  Icon(Icons.reply_rounded, size: 15, color: p.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Đang trả lời ${replyingTo!.senderName}: ${replyingTo!.body}',
                      style: TextStyle(fontSize: 11, color: p.textSecondary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: onCancelReply,
                    iconSize: 14,
                    constraints: const BoxConstraints(
                      minWidth: 24,
                      minHeight: 24,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.close_rounded, color: p.textMuted),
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
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  decoration: BoxDecoration(
                    color: p.isLight ? p.surface : const Color(0xFF101017),
                    borderRadius: BorderRadius.circular(12),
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
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              '${matchedCmds.length} lệnh',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: p.textMuted,
                              ),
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
                                          color: p.accent.withValues(
                                            alpha: 0.35,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        item.cmd,
                                        style: TextStyle(
                                          fontSize: 11.5,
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
                                          fontSize: 11,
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
                                          fontSize: 11,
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
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                decoration: BoxDecoration(
                  color: p.isLight ? p.surface : const Color(0xFF101017),
                  borderRadius: BorderRadius.circular(12),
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
                            Icons.album_rounded,
                            size: 14,
                            color: p.accent,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Chọn album để phát trong phòng thoại',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            '${matches.length} album',
                            style: TextStyle(fontSize: 10.5, color: p.textMuted),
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
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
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
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            '${alb.trackCount} bài',
                                            style: TextStyle(
                                              fontSize: 10.5,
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
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: p.isLight ? p.surface : const Color(0xFF0D0D12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  Builder(
                    builder: (btnCtx) => IconButton(
                      tooltip: 'Đính kèm & Chia sẻ',
                      onPressed: () => _showComposerPlusMenu(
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
                                onUnavailable(
                                  'Không thể tải ảnh lên Cloud R2.',
                                );
                              }
                            }
                          } else if (choice == 'file') {
                            final path = await Win32Bridge.pickAudioFile();
                            if (path != null && path.isNotEmpty) {
                              final nameOnly = path
                                  .split(RegExp(r'[/\\]'))
                                  .last;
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
                                onUnavailable(
                                  'Không thể tải tệp lên Cloud R2.',
                                );
                              }
                            }
                          }
                        },
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      icon: Icon(
                        Icons.add_rounded,
                        size: 18,
                        color: p.textMuted,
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
                        style: TextStyle(fontSize: 13, color: p.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Nhắn #$name',
                          hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Gửi tin nhắn',
                    onPressed: onSend,
                    iconSize: 18,
                    color: p.accent,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageTile extends StatefulWidget {
  const _MessageTile({
    required this.message,
    required this.palette,
    required this.onReply,
    this.controller,
    this.avatarUrl,
    this.roleBadge,
    this.pinned = false,
    this.onTogglePin,
  });

  final SpyJamMessageDto message;
  final SpyPalette palette;
  final VoidCallback onReply;
  final FerrumController? controller;
  final String? avatarUrl;
  final String? roleBadge;
  final bool pinned;
  final VoidCallback? onTogglePin;

  @override
  State<_MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<_MessageTile> {
  bool _hovered = false;

  String _initial(String name) {
    final t = name.trim();
    return t.isEmpty ? '?' : t.substring(0, 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final p = widget.palette;
    final handle = message.senderName.trim().toLowerCase().replaceAll(
      RegExp(r'\s+'),
      '',
    );
    final roleBadge = widget.roleBadge?.trim();
    final fallbackAvatar = Text(
      _initial(message.senderName),
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: p.accent,
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: _hovered
              ? p.surfaceElevated.withValues(alpha: 0.35)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            spyJamGlassTooltip(
              palette: p,
              message: message.senderName,
              hint: '@$handle • Thành viên SpyJam',
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                  border: Border.all(color: p.border),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: _buildSpyJamAvatarImage(
                  widget.avatarUrl,
                  size: 36,
                  fallback: fallbackAvatar,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      spyJamGlassTooltip(
                        palette: p,
                        message: message.senderName,
                        hint: '@$handle • Thành viên SpyJam',
                        child: Text(
                          message.senderName,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      if (roleBadge != null && roleBadge.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: p.accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: p.accent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            roleBadge.toUpperCase(),
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: p.accent,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Text(
                        message.createdAt,
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                      const Spacer(),
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 120),
                        opacity: _hovered || widget.pinned ? 1.0 : 0.0,
                        child: IgnorePointer(
                          ignoring: !_hovered && !widget.pinned,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.onTogglePin != null)
                                SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: IconButton(
                                    tooltip: widget.pinned
                                        ? 'Bỏ ghim tin nhắn'
                                        : 'Ghim tin nhắn',
                                    onPressed: widget.onTogglePin,
                                    padding: EdgeInsets.zero,
                                    iconSize: 13.5,
                                    color: widget.pinned
                                        ? p.accent
                                        : p.textSecondary,
                                    icon: Icon(
                                      widget.pinned
                                          ? Icons.push_pin_rounded
                                          : Icons.push_pin_outlined,
                                    ),
                                  ),
                                ),
                              if (_hovered)
                                SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: IconButton(
                                    tooltip: 'Trả lời',
                                    onPressed: widget.onReply,
                                    padding: EdgeInsets.zero,
                                    iconSize: 14,
                                    color: p.textSecondary,
                                    icon: const Icon(Icons.reply_rounded),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                if (message.replyPreview != null &&
                    message.replyPreview!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.reply_rounded, size: 12, color: p.textMuted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            message.replyPreview!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Builder(
                  builder: (context) {
                    if (message.body.startsWith('🎵 Đang nghe:')) {
                      final payload = message.body
                          .substring('🎵 Đang nghe:'.length)
                          .trim();
                      final albumSplit = payload.split(' · ');
                      final mainPart = albumSplit.first.trim();
                      final albumName = albumSplit.length > 1
                          ? albumSplit.sublist(1).join(' · ').trim()
                          : '';
                      final dashParts = mainPart.split(' — ');
                      final trackTitle = dashParts.first.trim();
                      final trackArtist = dashParts.length > 1
                          ? dashParts.sublist(1).join(' — ').trim()
                          : '';
                      return Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceElevated.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: p.accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.music_note_rounded,
                                size: 18,
                                color: p.accent,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    trackTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  if (trackArtist.isNotEmpty ||
                                      albumName.isNotEmpty)
                                    Text(
                                      [
                                        if (trackArtist.isNotEmpty) trackArtist,
                                        if (albumName.isNotEmpty) albumName,
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Tooltip(
                              message: 'Phát bài hát',
                              child: Material(
                                color: p.accent,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () {
                                    final ctrl = widget.controller;
                                    if (ctrl == null) return;
                                    final query = trackArtist.isNotEmpty
                                        ? '$trackTitle $trackArtist'
                                        : trackTitle;
                                    ctrl.setSection(NavSection.search);
                                    ctrl.search(query);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Icon(
                                      Icons.play_arrow_rounded,
                                      size: 16,
                                      color: p.onAccent,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return Text(
                      message.body,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: p.textPrimary.withValues(alpha: 0.88),
                      ),
                    );
                  },
                ),
                Builder(
                  builder: (context) {
                    var img =
                        (message.imageUrl != null &&
                            (message.imageUrl!.startsWith('http://') ||
                                message.imageUrl!.startsWith('https://')))
                        ? message.imageUrl
                        : null;
                    img ??= _extractChatImageUrl(message.body);
                    if (img == null) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 360,
                          maxHeight: 240,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            img,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (message.sharedAlbumTitle != null &&
                    message.sharedAlbumTitle!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.album_rounded, size: 16, color: p.accent),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '${message.sharedAlbumTitle} (${message.sharedAlbumCount} bài)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Tooltip(
                          message: 'Phát Album',
                          child: Material(
                            color: p.accent,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () async {
                                final ctrl = widget.controller;
                                if (ctrl == null) return;
                                final title = message.sharedAlbumTitle!;
                                AlbumSummary? matched;
                                for (final a in ctrl.albums) {
                                  if (a.name.trim().toLowerCase() ==
                                      title.trim().toLowerCase()) {
                                    matched = a;
                                    break;
                                  }
                                }
                                if (matched != null && ctrl.rustReady) {
                                  try {
                                    final tracks = await rust
                                        .libraryAlbumGetTracks(
                                          albumId: matched.id,
                                        );
                                    if (tracks.isNotEmpty) {
                                      await ctrl.playTrack(
                                        tracks.first,
                                        queue: tracks,
                                      );
                                      return;
                                    }
                                  } catch (_) {}
                                }
                                ctrl.setSection(NavSection.search);
                                ctrl.search(title);
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(5),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  size: 14,
                                  color: p.onAccent,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (message.reactions.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: message.reactions
                        .map(
                          (r) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: p.isLight
                                  ? p.surfaceElevated
                                  : const Color(0x26FFFFFF),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: p.border),
                            ),
                            child: Text(
                              r,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _MemberSidebar extends StatelessWidget {
  const _MemberSidebar({
    required this.controller,
    required this.palette,
    required this.serverName,
    required this.onClose,
    this.onMessageMember,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String serverName;
  final VoidCallback onClose;
  final ValueChanged<String>? onMessageMember;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final names = <String>[];
    for (final m in c.spyMessages) {
      final n = m.senderName.trim();
      if (n.isEmpty) continue;
      if (!names.any((e) => e.toLowerCase() == n.toLowerCase())) {
        names.add(n);
      }
    }
    final selfName =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Khách';
    final hasRealMembers = c.spyMembers.isNotEmpty;
    final onlineMembers = <SpyJamMember>[];
    final offlineMembers = <SpyJamMember>[];
    if (hasRealMembers) {
      for (final m in c.spyMembers) {
        if (m.isOnline) {
          onlineMembers.add(m);
        } else {
          offlineMembers.add(m);
        }
      }
      final hasSelf = c.spyMembers.any(
        (m) =>
            (c.authSession.authenticated &&
                c.authSession.userId.isNotEmpty &&
                m.id == c.authSession.userId) ||
            m.displayName.toLowerCase() == selfName.toLowerCase(),
      );
      if (!hasSelf && c.authSession.authenticated) {
        onlineMembers.insert(
          0,
          SpyJamMember(
            id: c.authSession.userId,
            username: selfName.toLowerCase().replaceAll(RegExp(r'\s+'), ''),
            displayName: selfName,
            roleLabel: c.activeServerId == 'srv_spytify_official'
                ? null
                : 'chủ',
            isOnline: true,
          ),
        );
      }
    }
    if (!hasRealMembers &&
        !names.any((e) => e.toLowerCase() == selfName.toLowerCase())) {
      names.insert(0, selfName);
    }
    final others = names
        .where((n) => n.toLowerCase() != selfName.toLowerCase())
        .toList();
    final total = hasRealMembers
        ? (onlineMembers.length + offlineMembers.length + 1)
        : (names.length + 1); // + bot

    return Container(
      width: 224,
      decoration: BoxDecoration(
        color: p.isGlass
            ? p.surface.withValues(alpha: 0.42)
            : (p.isLight
                  ? p.surface.withValues(alpha: 0.55)
                  : const Color(0xFF0B0B0B)),
        border: Border(left: BorderSide(color: p.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'THÀNH VIÊN — $total',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        serverName,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 24,
                  height: 24,
                  child: IconButton(
                    tooltip: 'Đóng danh sách thành viên',
                    onPressed: onClose,
                    padding: EdgeInsets.zero,
                    iconSize: 14,
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 76),
              children: [
                _memberSectionTitle(p, 'BOT PHÁT NHẠC — 1'),
                _memberRow(
                  context,
                  p,
                  id: 'bot_rhythm',
                  icon: Icons.music_note_rounded,
                  name: 'Rhythm',
                  subtitle: 'Sẵn sàng nhận lệ',
                  tags: kRhythmBotTags,
                  isBot: true,
                ),
                const SizedBox(height: 14),
                if (hasRealMembers) ...[
                  _memberSectionTitle(p, 'TRỰC TUYẾN — ${onlineMembers.length}'),
                  for (final m in onlineMembers)
                    _memberRow(
                      context,
                      p,
                      id: m.id,
                      initial: m.displayName,
                      name: m.displayName,
                      avatarUrl: m.avatarUrl,
                      bannerUrl: m.bannerUrl,
                      bannerColor: m.bannerColor,
                      bio: m.bio,
                      roleLabel: m.roleLabel,
                      handleOverride: m.username,
                      tags: m.tags,
                      online: true,
                      status: controller.memberStatusFor(
                        m.id,
                        username: m.username,
                      ),
                      subtitle: () {
                        final peer = controller.peerPresenceFor(
                          m.id,
                          username: m.username,
                        );
                        if (peer?.listening != null &&
                            peer!.listening!.trim().isNotEmpty) {
                          return '🎵 ${peer.listening!.trim()}';
                        }
                        if (m.thought != null && m.thought!.trim().isNotEmpty) {
                          return m.thought!.trim();
                        }
                        return null;
                      }(),
                      isSelf:
                          (controller.authSession.authenticated &&
                              controller.authSession.userId.isNotEmpty &&
                              m.id == controller.authSession.userId) ||
                          m.displayName.toLowerCase() == selfName.toLowerCase(),
                    ),
                  if (offlineMembers.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _memberSectionTitle(
                      p,
                      'NGOẠI TUYẾN — ${offlineMembers.length}',
                    ),
                    for (final m in offlineMembers)
                      _memberRow(
                        context,
                        p,
                        id: m.id,
                        initial: m.displayName,
                        name: m.displayName,
                        avatarUrl: m.avatarUrl,
                        bannerUrl: m.bannerUrl,
                        bannerColor: m.bannerColor,
                        bio: m.bio,
                        roleLabel: m.roleLabel,
                        handleOverride: m.username,
                        tags: m.tags,
                        isSelf:
                            (controller.authSession.authenticated &&
                                controller.authSession.userId.isNotEmpty &&
                                m.id == controller.authSession.userId) ||
                            m.displayName.toLowerCase() ==
                                selfName.toLowerCase(),
                      ),
                  ],
                ] else ...[
                  _memberSectionTitle(p, 'TRỰC TUYẾN — 1'),
                  _memberRow(
                    context,
                    p,
                    id: controller.authSession.userId.isNotEmpty
                        ? controller.authSession.userId
                        : 'usr_me',
                    initial: selfName,
                    name: selfName,
                    avatarUrl: controller.profileAvatarPath,
                    bannerUrl: controller.profileBannerPath,
                    online: true,
                    isSelf: true,
                  ),
                  if (others.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _memberSectionTitle(p, 'NGOẠI TUYẾN — ${others.length}'),
                    for (final name in others)
                      _memberRow(
                        context,
                        p,
                        id: name.toLowerCase().replaceAll(RegExp(r'\s+'), '_'),
                        initial: name,
                        name: name,
                      ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _memberSectionTitle(SpyPalette p, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: p.textMuted,
        ),
      ),
    );
  }

  Widget _memberRow(
    BuildContext context,
    SpyPalette p, {
    String? id,
    String? initial,
    IconData? icon,
    String? avatarUrl,
    String? bannerUrl,
    String? bannerColor,
    String? bio,
    String? roleLabel,
    String? handleOverride,
    List<SpyJamTag> tags = const [],
    required String name,
    String? subtitle,
    bool online = false,
    String status = 'online',
    bool isBot = false,
    bool isSelf = false,
  }) {
    final handle =
        (handleOverride != null && handleOverride.trim().isNotEmpty)
        ? handleOverride.trim()
        : name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final fallbackAvatarText = Text(
      (initial ?? name).isEmpty
          ? '?'
          : (initial ?? name).substring(0, 1).toUpperCase(),
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: online ? p.accent : p.textSecondary,
      ),
    );
    final rowBody = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isBot
                      ? p.accent.withValues(alpha: 0.18)
                      : p.surfaceElevated,
                  border: Border.all(color: p.border),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: icon != null
                    ? Icon(icon, size: 15, color: p.accent)
                    : SizedBox.expand(
                        child: _buildSpyJamAvatarImage(
                          avatarUrl,
                          size: 32,
                          fallback: Center(child: fallbackAvatarText),
                        ),
                      ),
              ),
              if (online && !isBot)
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: switch (status) {
                        'idle' => const Color(0xFFF59E0B),
                        'dnd' => const Color(0xFFEF4444),
                        _ => const Color(0xFF10B981),
                      },
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: p.isLight
                            ? Colors.white
                            : const Color(0xFF0B0B0B),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (roleLabel != null && roleLabel.isNotEmpty) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: switch (roleLabel) {
                            'CHỦ' => const Color(0x26F59E0B),
                            'MOD' => const Color(0x2494A3B8),
                            _ => p.accent.withValues(alpha: 0.18),
                          },
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: switch (roleLabel) {
                              'CHỦ' => const Color(0x66F59E0B),
                              'MOD' => const Color(0x4D94A3B8),
                              _ => p.accent.withValues(alpha: 0.4),
                            },
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          roleLabel,
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: switch (roleLabel) {
                              'CHỦ' => const Color(0xFFF59E0B),
                              'MOD' => const Color(0xFFCBD5E1),
                              _ => p.accent,
                            },
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: p.textMuted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    final entityId = (id != null && id.isNotEmpty) ? id : handle;
    final openProfile = isBot
        ? null
        : () => showMemberProfileDialog(
              context,
              controller,
              p,
              name: name,
              handle: handle,
              role: switch (roleLabel) {
                'CHỦ' => 'Chủ server',
                'MOD' => 'Mod',
                'ADMIN' => 'Admin',
                _ => 'Thành viên',
              },
              onMessage: () => onMessageMember?.call(name),
            );
    return _MemberHoverRow(
      palette: p,
      name: name,
      handle: handle,
      initial: initial,
      icon: icon,
      avatarUrl: avatarUrl,
      bannerUrl: bannerUrl,
      bannerColor: bannerColor,
      bio: bio,
      roleLabel: roleLabel,
      subtitle: subtitle,
      tags: tags,
      online: online,
      isBot: isBot,
      onTap: openProfile,
      onSecondaryTapDown: (d) => _showDiscordEntityContextMenu(
        context,
        globalPosition: d.globalPosition,
        controller: controller,
        palette: p,
        id: entityId,
        displayName: name,
        isBot: isBot,
        isSelf: isSelf,
        onOpenProfile: openProfile,
        onMessage: (!isBot && !isSelf && onMessageMember != null)
            ? () => onMessageMember!(name)
            : null,
      ),
      child: rowBody,
    );
  }
}

class _MemberHoverRow extends StatefulWidget {
  const _MemberHoverRow({
    required this.palette,
    required this.name,
    required this.handle,
    required this.child,
    this.initial,
    this.icon,
    this.avatarUrl,
    this.bannerUrl,
    this.bannerColor,
    this.bio,
    this.roleLabel,
    this.subtitle,
    this.tags = const [],
    this.online = false,
    this.isBot = false,
    this.onTap,
    this.onSecondaryTapDown,
  });

  final SpyPalette palette;
  final String name;
  final String handle;
  final Widget child;
  final ValueChanged<TapDownDetails>? onSecondaryTapDown;
  final String? initial;
  final IconData? icon;
  final String? avatarUrl;
  final String? bannerUrl;
  final String? bannerColor;
  final String? bio;
  final String? roleLabel;
  final String? subtitle;
  final List<SpyJamTag> tags;
  final bool online;
  final bool isBot;
  final VoidCallback? onTap;

  @override
  State<_MemberHoverRow> createState() => _MemberHoverRowState();
}

class _MemberHoverRowState extends State<_MemberHoverRow> {
  final LayerLink _link = LayerLink();
  OverlayEntry? _entry;
  bool _hovered = false;
  Timer? _showTimer;

  @override
  void dispose() {
    _showTimer?.cancel();
    _removeCard();
    super.dispose();
  }

  void _removeCard() {
    _entry?.remove();
    _entry = null;
  }

  void _scheduleShow() {
    _showTimer?.cancel();
    _showTimer = Timer(const Duration(milliseconds: 160), () {
      if (!mounted || !_hovered) return;
      _showCard();
    });
  }

  void _showCard() {
    if (_entry != null) return;
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    final p = widget.palette;
    final opaqueSurface = p.isLight ? Colors.white : const Color(0xFF12131B);
    final opaqueAvatarBg = p.isLight
        ? const Color(0xFFEFF3F8)
        : const Color(0xFF1C2030);
    final customBannerColor = _parseSpyJamHexColor(widget.bannerColor);
    final bannerFallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            (customBannerColor ?? p.accent).withValues(alpha: 0.72),
            const Color(0xFF1A1D29),
          ],
        ),
      ),
    );
    final cleanBio = widget.bio?.trim();

    _entry = OverlayEntry(
      builder: (_) => Positioned(
        width: 300,
        child: CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.centerLeft,
          followerAnchor: Alignment.centerRight,
          offset: const Offset(-10, 0),
          child: IgnorePointer(
            child: Material(
              color: Colors.transparent,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                builder: (_, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset((1 - t) * 8, 0),
                    child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
                  ),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: opaqueSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: p.isLight
                          ? p.borderStrong
                          : Colors.white.withValues(alpha: 0.12),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: p.isLight ? 0.18 : 0.62,
                        ),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          SizedBox(
                            height: 100,
                            width: double.infinity,
                            child: _buildSpyJamBannerImage(
                              widget.bannerUrl,
                              fallback: bannerFallback,
                            ),
                          ),
                          Positioned(
                            top: 8,
                            right: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.2),
                                ),
                              ),
                              child: Text(
                                widget.isBot
                                    ? 'Bot nhạc'
                                    : switch (widget.roleLabel) {
                                        'CHỦ' => 'Chủ server',
                                        'MOD' => 'Mod',
                                        'ADMIN' => 'Admin',
                                        _ => 'Thành viên',
                                      },
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 14,
                            bottom: -32,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: widget.isBot
                                        ? Color.alphaBlend(
                                            p.accent.withValues(alpha: 0.22),
                                            opaqueAvatarBg,
                                          )
                                        : opaqueAvatarBg,
                                    border: Border.all(
                                      color: opaqueSurface,
                                      width: 3.5,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  alignment: Alignment.center,
                                  child: widget.icon != null
                                      ? Icon(
                                          widget.icon,
                                          size: 26,
                                          color: p.accent,
                                        )
                                      : ClipOval(
                                          child: SizedBox.expand(
                                            child: _buildSpyJamAvatarImage(
                                              widget.avatarUrl,
                                              size: 64,
                                              fallback: Center(
                                                child: Text(
                                                  (widget.initial ??
                                                              widget.name)
                                                          .isEmpty
                                                      ? '?'
                                                      : (widget.initial ??
                                                                widget.name)
                                                            .substring(0, 1)
                                                            .toUpperCase(),
                                                  style: TextStyle(
                                                    fontSize: 20,
                                                    fontWeight: FontWeight.w800,
                                                    color: widget.online
                                                        ? p.accent
                                                        : p.textPrimary,
                                                  ),
                                                ),
                                              ),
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
                                      color: widget.online || widget.isBot
                                          ? const Color(0xFF10B981)
                                          : p.textMuted,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: opaqueSurface,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 38, 14, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              '@${widget.handle}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                            if (cleanBio != null && cleanBio.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                cleanBio,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.38,
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                            if (widget.tags.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 5,
                                runSpacing: 5,
                                children: [
                                  for (final tag in widget.tags)
                                    Builder(
                                      builder: (_) {
                                        final c =
                                            _parseSpyJamHexColor(tag.color) ??
                                            p.accent;
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2.5,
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
                                                    fontSize: 9.5,
                                                  ),
                                                ),
                                                const SizedBox(width: 3),
                                              ] else ...[
                                                Container(
                                                  width: 5,
                                                  height: 5,
                                                  decoration: BoxDecoration(
                                                    color: c,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                              ],
                                              Text(
                                                tag.name,
                                                style: TextStyle(
                                                  fontSize: 10,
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
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.accent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    widget.isBot
                                        ? 'BOT NHẠC'
                                        : (widget.subtitle ??
                                              (widget.online
                                                  ? 'Trực tuyến'
                                                  : 'Ngoại tuyến')),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.accent,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  widget.isBot ? 'Sẵn sàng' : 'Bấm để xem',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: p.textMuted,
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
            ),
          ),
        ),
      ),
    );
    overlay.insert(_entry!);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return CompositedTransformTarget(
      link: _link,
      child: MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) {
          setState(() => _hovered = true);
          _scheduleShow();
        },
        onExit: (_) {
          _showTimer?.cancel();
          setState(() => _hovered = false);
          _removeCard();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapDown: widget.onSecondaryTapDown == null
              ? null
              : (d) {
                  _showTimer?.cancel();
                  _removeCard();
                  widget.onSecondaryTapDown!(d);
                },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              color: _hovered
                  ? (p.isLight
                        ? const Color(0x0A000000)
                        : const Color(0x0FFFFFFF))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: widget.onTap == null
                ? widget.child
                : InkWell(
                    onTap: () {
                      _removeCard();
                    widget.onTap?.call();
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: widget.child,
                ),
          ),
        ),
      ),
    );
  }
}

class _VoiceProfileCard extends StatefulWidget {
  const _VoiceProfileCard({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_VoiceProfileCard> createState() => _VoiceProfileCardState();
}

class _VoiceProfileCardState extends State<_VoiceProfileCard> {
  final LayerLink _profileLink = LayerLink();
  final LayerLink _statusLink = LayerLink();
  OverlayEntry? _popoverEntry;
  Timer? _statusHideTimer;
  bool _hoveringProfile = false;
  bool _showStatusChoices = false;
  bool _hoveringStatusTrigger = false;
  bool _hoveringStatusMenu = false;

  @override
  void dispose() {
    _closePopover();
    super.dispose();
  }

  void _closePopover() {
    _statusHideTimer?.cancel();
    _statusHideTimer = null;
    _hoveringStatusTrigger = false;
    _hoveringStatusMenu = false;
    _popoverEntry?.remove();
    _popoverEntry = null;
    _showStatusChoices = false;
  }

  Color _presenceColor(String status) => switch (status) {
    'idle' => const Color(0xFFF59E0B),
    'dnd' => const Color(0xFFEF4444),
    'invisible' => const Color(0xFF6B7280),
    _ => const Color(0xFF10B981),
  };

  String _presenceLabel(String status) => switch (status) {
    'idle' => 'Vắng mặt',
    'dnd' => 'Không làm phiền',
    'invisible' => 'Ẩn',
    _ => 'Trực tuyến',
  };

  Widget _buildDockAvatar(FerrumController c, SpyPalette p, String name) {
    final fallback = Text(
      name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: p.accent,
      ),
    );
    final avatar = c.profileAvatarPath?.trim();
    if (avatar != null && avatar.isNotEmpty) {
      return ClipOval(
        child: _buildSpyJamAvatarImage(avatar, size: 34, fallback: fallback),
      );
    }
    return fallback;
  }

  void _togglePopover(BuildContext context) {
    if (_popoverEntry != null) {
      _closePopover();
      return;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final c = widget.controller;
    final p = widget.palette;
    final opaqueSurface = p.isLight ? Colors.white : const Color(0xFF101118);
    final opaqueAvatarBg = p.isLight
        ? const Color(0xFFEFF3F8)
        : const Color(0xFF1C2030);
    final name =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Khách';
    final handle = c.profileUsername.trim().isNotEmpty
        ? c.profileUsername.trim()
        : name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final thoughtText = c.profileThought.trim().isNotEmpty
        ? c.profileThought.trim()
        : handle;
    final bannerHex =
        _parseSpyJamHexColor(c.profileBannerColor) ?? const Color(0xFF1E293B);

    _popoverEntry = OverlayEntry(
      builder: (overlayCtx) {
        return StatefulBuilder(
          builder: (ctx, setOverlayState) {
            final status = c.spyPresenceStatus;
            void showStatusFlyout() {
              _statusHideTimer?.cancel();
              _statusHideTimer = null;
              if (!_showStatusChoices && _popoverEntry != null) {
                setOverlayState(() => _showStatusChoices = true);
              }
            }

            void scheduleHideStatusFlyout() {
              _statusHideTimer?.cancel();
              _statusHideTimer = Timer(const Duration(milliseconds: 180), () {
                if (_popoverEntry == null) return;
                if (!_hoveringStatusTrigger &&
                    !_hoveringStatusMenu &&
                    _showStatusChoices) {
                  setOverlayState(() => _showStatusChoices = false);
                }
              });
            }

            return Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _closePopover,
                  ),
                ),
                Positioned(
                  width: 288,
                  child: CompositedTransformFollower(
                    link: _profileLink,
                    showWhenUnlinked: false,
                    targetAnchor: Alignment.topLeft,
                    followerAnchor: Alignment.bottomLeft,
                    offset: const Offset(0, -10),
                    child: Material(
                      color: Colors.transparent,
                      child: Container(
                        decoration: BoxDecoration(
                          color: opaqueSurface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: p.borderStrong),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: 28,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                SizedBox(
                                  height: 92,
                                  width: double.infinity,
                                  child: _buildSpyJamBannerImage(
                                    c.profileBannerPath,
                                    fallback: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            bannerHex,
                                            Color.lerp(
                                              bannerHex,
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
                                        width: 62,
                                        height: 62,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: opaqueAvatarBg,
                                          border: Border.all(
                                            color: opaqueSurface,
                                            width: 3.5,
                                          ),
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        alignment: Alignment.center,
                                        child: ClipOval(
                                          child: SizedBox.expand(
                                            child: _buildSpyJamAvatarImage(
                                              c.profileAvatarPath,
                                              size: 62,
                                              fallback: Center(
                                                child: Text(
                                                  name.isEmpty
                                                      ? '?'
                                                      : name[0].toUpperCase(),
                                                  style: TextStyle(
                                                    fontSize: 22,
                                                    fontWeight: FontWeight.w800,
                                                    color: p.accent,
                                                  ),
                                                ),
                                              ),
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
                                            color: _presenceColor(status),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: opaqueSurface,
                                              width: 2,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Positioned(
                                  left: 86,
                                  bottom: -24,
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      maxWidth: 184,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.isLight
                                          ? const Color(0xFFF1F5F9)
                                          : const Color(0xFF1E202B),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: Text(
                                      thoughtText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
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
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    name,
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
                                      fontSize: 11.5,
                                      color: p.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Container(
                                    decoration: BoxDecoration(
                                      color: p.isLight
                                          ? p.surfaceElevated
                                          : const Color(0xFF171923),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: Column(
                                      children: [
                                        InkWell(
                                          onTap: () {
                                            _closePopover();
                                            showSpyJamProfileEditorDialog(
                                              context,
                                              c,
                                              p,
                                            );
                                          },
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                top: Radius.circular(10),
                                              ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 9,
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.edit_outlined,
                                                  size: 14,
                                                  color: p.textSecondary,
                                                ),
                                                const SizedBox(width: 9),
                                                Text(
                                                  'Sửa Hồ Sơ',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        Divider(height: 1, color: p.border),
                                        CompositedTransformTarget(
                                          link: _statusLink,
                                          child: MouseRegion(
                                            onEnter: (_) {
                                              _hoveringStatusTrigger = true;
                                              showStatusFlyout();
                                            },
                                            onExit: (_) {
                                              _hoveringStatusTrigger = false;
                                              scheduleHideStatusFlyout();
                                            },
                                            child: InkWell(
                                              onTap: () => setOverlayState(
                                                () => _showStatusChoices =
                                                    !_showStatusChoices,
                                              ),
                                              borderRadius:
                                                  const BorderRadius.vertical(
                                                    bottom: Radius.circular(10),
                                                  ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 9,
                                                    ),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      width: 9,
                                                      height: 9,
                                                      decoration: BoxDecoration(
                                                        color: _presenceColor(
                                                          status,
                                                        ),
                                                        shape: BoxShape.circle,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: Text(
                                                        _presenceLabel(status),
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: p.textPrimary,
                                                        ),
                                                      ),
                                                    ),
                                                    Icon(
                                                      Icons
                                                          .chevron_right_rounded,
                                                      size: 16,
                                                      color: _showStatusChoices
                                                          ? p.textPrimary
                                                          : p.textMuted,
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
                                  const SizedBox(height: 8),
                                  Container(
                                    decoration: BoxDecoration(
                                      color: p.isLight
                                          ? p.surfaceElevated
                                          : const Color(0xFF171923),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: InkWell(
                                      onTap: () {
                                        final idToCopy =
                                            c.authSession.userId.trim()
                                                .isNotEmpty
                                            ? c.authSession.userId.trim()
                                            : handle;
                                        Clipboard.setData(
                                          ClipboardData(text: idToCopy),
                                        );
                                        _closePopover();
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Đã sao chép ID người dùng.',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                            duration: Duration(seconds: 2),
                                          ),
                                        );
                                      },
                                      borderRadius: BorderRadius.circular(10),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 9,
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.copy_rounded,
                                              size: 14,
                                              color: p.textSecondary,
                                            ),
                                            const SizedBox(width: 9),
                                            Text(
                                              'Sao chép ID Người Dùng',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: p.textPrimary,
                                              ),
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
                      ),
                    ),
                  ),
                ),
                if (_showStatusChoices)
                  Positioned(
                    width: 196,
                    child: CompositedTransformFollower(
                      link: _statusLink,
                      showWhenUnlinked: false,
                      targetAnchor: Alignment.topRight,
                      followerAnchor: Alignment.topLeft,
                      offset: const Offset(8, -4),
                      child: MouseRegion(
                        onEnter: (_) {
                          _hoveringStatusMenu = true;
                          showStatusFlyout();
                        },
                        onExit: (_) {
                          _hoveringStatusMenu = false;
                          scheduleHideStatusFlyout();
                        },
                        child: Material(
                          color: Colors.transparent,
                          child: Container(
                            decoration: BoxDecoration(
                              color: opaqueSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.borderStrong),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.52),
                                  blurRadius: 20,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final opt in const [
                                    ('online', 'Trực tuyến'),
                                    ('idle', 'Vắng mặt'),
                                    ('dnd', 'Không làm phiền'),
                                    ('invisible', 'Ẩn'),
                                  ])
                                    InkWell(
                                      onTap: () {
                                        c.setSpyPresenceStatus(opt.$1);
                                        setOverlayState(() {
                                          _hoveringStatusMenu = false;
                                          _hoveringStatusTrigger = false;
                                          _showStatusChoices = false;
                                        });
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 8,
                                              height: 8,
                                              decoration: BoxDecoration(
                                                color: _presenceColor(opt.$1),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            const SizedBox(width: 9),
                                            Expanded(
                                              child: Text(
                                                opt.$2,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: status == opt.$1
                                                      ? p.textPrimary
                                                      : p.textSecondary,
                                                  fontWeight: status == opt.$1
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                            if (status == opt.$1)
                                              Icon(
                                                Icons.check_rounded,
                                                size: 14,
                                                color: p.accent,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
    overlay.insert(_popoverEntry!);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final name =
        c.authSession.authenticated &&
            c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Khách';
    final handle = c.profileUsername.trim().isNotEmpty
        ? c.profileUsername.trim()
        : name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final thought = c.profileThought.trim().isNotEmpty
        ? c.profileThought.trim()
        : 'Just vibing';
    final statusColor = _presenceColor(c.spyPresenceStatus);

    return CompositedTransformTarget(
      link: _profileLink,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: p.isLight ? p.surface : const Color(0xE60E0E0E),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x99000000),
              blurRadius: 18,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Tooltip(
                message: 'Bấm để mở thẻ hồ sơ & điều chỉnh trạng thái',
                waitDuration: const Duration(milliseconds: 500),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _hoveringProfile = true),
                  onExit: (_) => setState(() => _hoveringProfile = false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _togglePopover(context),
                    child: Row(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: p.accent.withValues(alpha: 0.125),
                                shape: BoxShape.circle,
                              ),
                              clipBehavior: Clip.antiAlias,
                              alignment: Alignment.center,
                              child: _buildDockAvatar(c, p, name),
                            ),
                            Positioned(
                              right: -1,
                              bottom: -1,
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: statusColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: p.sidebarBg,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                              ClipRect(
                                child: SizedBox(
                                  height: 15,
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 180),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    layoutBuilder:
                                        (currentChild, previousChildren) =>
                                            Stack(
                                              alignment: Alignment.centerLeft,
                                              children: [
                                                ...previousChildren,
                                                ?currentChild,
                                              ],
                                            ),
                                    transitionBuilder: (child, animation) {
                                      final isIncoming =
                                          child.key ==
                                          ValueKey(
                                            _hoveringProfile
                                                ? 'username'
                                                : 'thought',
                                          );
                                      final beginOffset = isIncoming
                                          ? const Offset(0, 1)
                                          : const Offset(0, -1);
                                      return SlideTransition(
                                        position: Tween<Offset>(
                                          begin: beginOffset,
                                          end: Offset.zero,
                                        ).animate(animation),
                                        child: FadeTransition(
                                          opacity: animation,
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: Text(
                                      _hoveringProfile ? handle : thought,
                                      key: ValueKey(
                                        _hoveringProfile
                                            ? 'username'
                                            : 'thought',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: _hoveringProfile
                                            ? p.textSecondary
                                            : p.textMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 28,
              height: 28,
              child: IconButton(
                tooltip: c.micMuted ? 'Bật Mic' : 'Tắt Mic',
                onPressed: c.toggleMicMute,
                padding: EdgeInsets.zero,
                iconSize: 16,
                color: c.micMuted ? p.danger : p.textMuted,
                icon: Icon(
                  c.micMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                ),
              ),
            ),
            SizedBox(
              width: 28,
              height: 28,
              child: IconButton(
                tooltip: 'Bật/Tắt Loa',
                onPressed: () => c.toggleVoiceCall(),
                padding: EdgeInsets.zero,
                iconSize: 16,
                color: c.inVoiceCall ? p.success : p.textMuted,
                icon: Icon(
                  c.inVoiceCall
                      ? Icons.headset_rounded
                      : Icons.headset_mic_rounded,
                ),
              ),
            ),
            SizedBox(
              width: 28,
              height: 28,
              child: IconButton(
                tooltip: 'Cài đặt Thoại & Video',
                onPressed: () => showVoiceVideoSettingsDialog(context, c, p),
                padding: EdgeInsets.zero,
                iconSize: 16,
                color: p.textMuted,
                icon: const Icon(Icons.settings_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniIcon extends StatelessWidget {
  const _MiniIcon({
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
  });

  final SpyPalette palette;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return spyJamGlassTooltip(
      palette: p,
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: selected ? p.surfaceElevated : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: selected ? p.border : Colors.transparent),
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 15,
            color: selected ? p.textPrimary : p.textMuted,
          ),
        ),
      ),
    );
  }
}

class _FriendsView extends StatefulWidget {
  const _FriendsView({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_FriendsView> createState() => _FriendsViewState();
}

class _FriendsViewState extends State<_FriendsView> {
  int _filter = 0;
  String _tab = 'Trực tuyến';
  String? _activeDmFriend;
  bool _dmCameraOn = false;
  String _autoDeleteMode = 'Tắt (Giữ vĩnh viễn)';
  final TextEditingController _dmCtrl = TextEditingController();
  final TextEditingController _addFriendCtrl = TextEditingController();
  final TextEditingController _searchFriendsCtrl = TextEditingController();
  String _addFriendQuery = '';
  String _searchQuery = '';
  String? _addFriendNotice;
  final Map<String, List<({String sender, String text, String time})>>
  _dmThreads = {};

  static const _tabs = [
    'Trực tuyến',
    'Tất cả',
    'Đang theo dõi & Lời mời',
    'Thêm bạn',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.controller.spyMembers.isEmpty) {
      unawaited(widget.controller.loadSpyJamMembers());
    }
    unawaited(widget.controller.loadCloudFollowGraph());
  }

  @override
  void dispose() {
    _dmCtrl.dispose();
    _addFriendCtrl.dispose();
    _searchFriendsCtrl.dispose();
    super.dispose();
  }

  void _selectTabIndex(int idx) {
    setState(() {
      _activeDmFriend = null;
      _filter = idx.clamp(0, _tabs.length - 1);
      _tab = _tabs[_filter];
    });
  }

  void _selectTabName(String tab) {
    final idx = _tabs.indexOf(tab);
    setState(() {
      _activeDmFriend = null;
      _tab = tab;
      if (idx >= 0) _filter = idx;
    });
  }

  void _submitFriendRequest(FerrumController c, [String? explicitUsername]) {
    final raw = (explicitUsername ?? _addFriendCtrl.text).trim();
    final clean = raw.replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    if (clean.isEmpty) {
      setState(
        () => _addFriendNotice = 'Vui lòng nhập @username hoặc tên hiển thị.',
      );
      return;
    }
    final selfUser = c.authSession.authenticated
        ? c.authSession.displayName.trim().toLowerCase()
        : '';
    if (selfUser.isNotEmpty && clean == selfUser) {
      setState(
        () => _addFriendNotice = 'Bạn không thể tự gửi lời mời cho chính mình.',
      );
      return;
    }
    final match = c.spyMembers
        .where(
          (m) =>
              m.username.toLowerCase() == clean ||
              m.displayName.toLowerCase() == clean,
        )
        .firstOrNull;
    final targetHandle = (match?.username ?? clean).toLowerCase();
    final targetLabel = match?.displayName ?? '@$targetHandle';
    if (c.spyFriendUsernames.contains(targetHandle)) {
      setState(
        () => _addFriendNotice = '$targetLabel đã có trong danh sách bạn bè.',
      );
      return;
    }
    if (c.spyPendingRequestUsernames.contains(targetHandle)) {
      setState(
        () => _addFriendNotice = 'Đã gửi lời mời đến $targetLabel trước đó.',
      );
      return;
    }
    c.sendFriendRequest(targetHandle);
    if (explicitUsername == null) {
      _addFriendCtrl.clear();
      _addFriendQuery = '';
    }
    setState(() {
      _addFriendNotice = match != null
          ? 'Đã gửi lời mời kết bạn tới $targetLabel (@$targetHandle)!'
          : 'Đã gửi lời mời kết bạn tới @$targetHandle (lưu phiên hiện tại).';
    });
  }

  void _openDm(String friendName) {
    setState(() => _activeDmFriend = friendName);
    final c = widget.controller;
    final target = c.spyMembers
        .where(
          (m) =>
              m.displayName.trim().toLowerCase() ==
                  friendName.trim().toLowerCase() ||
              m.username.trim().toLowerCase() ==
                  friendName.trim().toLowerCase(),
        )
        .firstOrNull;
    if (target != null && c.authSession.authenticated && c.rustReady) {
      unawaited(
        c.fetchDmMessages(target.id).then((msgs) {
          if (!mounted || msgs.isEmpty) return;
          final selfName = c.authSession.displayName.trim().toLowerCase();
          setState(() {
            _dmThreads[friendName] = [
              for (final m in msgs)
                (
                  sender: m.senderName.trim().toLowerCase() == selfName
                      ? 'Bạn'
                      : m.senderName,
                  text: m.body,
                  time: m.createdAt,
                ),
            ];
          });
        }),
      );
    }
  }

  void _sendDm() {
    final friend = _activeDmFriend;
    final text = _dmCtrl.text.trim();
    if (friend == null || text.isEmpty) return;
    _dmCtrl.clear();
    final now = TimeOfDay.now();
    final stamp =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    setState(() {
      _dmThreads.putIfAbsent(friend, () => []);
      _dmThreads[friend]!.add((sender: 'Bạn', text: text, time: stamp));
    });
    final target = widget.controller.spyMembers
        .where(
          (m) =>
              m.displayName.trim().toLowerCase() ==
                  friend.trim().toLowerCase() ||
              m.username.trim().toLowerCase() == friend.trim().toLowerCase(),
        )
        .firstOrNull;
    if (target != null &&
        widget.controller.authSession.authenticated &&
        widget.controller.rustReady) {
      unawaited(widget.controller.sendDmMessage(target.id, text));
    }
  }

  Widget _buildAddFriendTab(
    FerrumController c,
    SpyPalette p,
    List<SpyJamMember> others,
  ) {
    final q = _addFriendQuery.trim().replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    final candidates = others.where((m) {
      if (q.isEmpty) return true;
      return m.username.toLowerCase().contains(q) ||
          m.displayName.toLowerCase().contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.surfaceElevated.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kết bạn bằng tên người dùng Spytify',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tìm và gửi lời mời kết bạn tới thành viên cộng đồng Spy Jam.',
                style: TextStyle(fontSize: 11.5, color: p.textMuted),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 38,
                      child: TextField(
                        controller: _addFriendCtrl,
                        onChanged: (v) => setState(() {
                          _addFriendQuery = v;
                          _addFriendNotice = null;
                        }),
                        onSubmitted: (_) => _submitFriendRequest(c),
                        style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Nhập @username hoặc tên hiển thị...',
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: p.textMuted,
                          ),
                          prefixIcon: Icon(
                            Icons.alternate_email_rounded,
                            size: 16,
                            color: p.textMuted,
                          ),
                          filled: true,
                          fillColor: p.background.withValues(alpha: 0.65),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.accent),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 38,
                    child: FilledButton.icon(
                      onPressed: () => _submitFriendRequest(c),
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      icon: const Icon(Icons.person_add_rounded, size: 15),
                      label: const Text(
                        'Gửi lời mời',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_addFriendNotice != null) ...[
                const SizedBox(height: 8),
                Text(
                  _addFriendNotice!,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'THÀNH VIÊN SPYTIFY (${candidates.length})',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.7,
            color: p.textMuted,
          ),
        ),
        const SizedBox(height: 8),
        if (candidates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'Không tìm thấy người dùng khớp từ khóa.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
          )
        else
          for (final m in candidates) ...[
            _buildMemberFriendCard(c, p, m),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _buildMemberFriendCard(
    FerrumController c,
    SpyPalette p,
    SpyJamMember m,
  ) {
    final handle = m.username.toLowerCase();
    final isFriend = c.spyFriendUsernames.contains(handle);
    final isPending = c.spyPendingRequestUsernames.contains(handle);
    final fallback = Text(
      m.displayName.isEmpty ? '?' : m.displayName[0].toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: m.isOnline ? p.accent : p.textSecondary,
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: p.surfaceElevated.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.surfaceElevated,
                  border: Border.all(color: p.border),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: _buildSpyJamAvatarImage(
                  m.avatarUrl,
                  size: 34,
                  fallback: fallback,
                ),
              ),
              if (m.isOnline)
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: switch (c.memberStatusFor(
                        m.id,
                        username: m.username,
                      )) {
                        'idle' => const Color(0xFFF59E0B),
                        'dnd' => const Color(0xFFEF4444),
                        _ => const Color(0xFF10B981),
                      },
                      shape: BoxShape.circle,
                      border: Border.all(color: p.background, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  '@${m.username}${m.isOnline ? ' · Trực tuyến' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isFriend)
            OutlinedButton.icon(
              onPressed: () => _openDm(m.displayName),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                side: BorderSide(color: p.borderStrong),
              ),
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 13),
              label: const Text('Nhắn tin', style: TextStyle(fontSize: 11)),
            )
          else if (isPending)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: () {
                    c.acceptFriendRequest(handle);
                    setState(() {});
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    side: BorderSide(color: p.accent.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    'Chấp nhận',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Hủy lời mời',
                  onPressed: () {
                    c.removeFriendOrRequest(handle);
                    setState(() {});
                  },
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size(28, 28),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(Icons.close_rounded, size: 15, color: p.textMuted),
                ),
              ],
            )
          else
            FilledButton.tonalIcon(
              onPressed: () => _submitFriendRequest(c, m.username),
              style: FilledButton.styleFrom(
                backgroundColor: p.accent.withValues(alpha: 0.14),
                foregroundColor: p.accent,
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 13),
              label: const Text(
                'Kết bạn',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final selfId = c.authSession.authenticated
        ? c.authSession.userId.trim()
        : '';
    final selfNameLower = c.authSession.authenticated
        ? c.authSession.displayName.trim().toLowerCase()
        : '';
    final others = c.spyMembers.where((m) {
      if (selfId.isNotEmpty && m.id == selfId) return false;
      if (selfNameLower.isNotEmpty &&
          (m.displayName.toLowerCase() == selfNameLower ||
              m.username.toLowerCase() == selfNameLower)) {
        return false;
      }
      return true;
    }).toList();

    final allFriends = others
        .where((m) => c.spyFriendUsernames.contains(m.username.toLowerCase()))
        .toList();
    final onlineFriends = allFriends.where((m) => m.isOnline).toList();
    final pendingMembers = <SpyJamMember>[
      for (final handle in c.spyPendingRequestUsernames)
        others.where((m) => m.username.toLowerCase() == handle).firstOrNull ??
            SpyJamMember(
              id: 'pending_$handle',
              username: handle,
              displayName: '@$handle',
              isOnline: false,
            ),
    ];

    final sq = _searchQuery.trim().toLowerCase();
    bool matchesSearch(SpyJamMember m) =>
        sq.isEmpty ||
        m.displayName.toLowerCase().contains(sq) ||
        m.username.toLowerCase().contains(sq);

    final shownList = switch (_tab) {
      'Tất cả' => allFriends.where(matchesSearch).toList(),
      'Đang theo dõi & Lời mời' => pendingMembers.where(matchesSearch).toList(),
      _ => onlineFriends.where(matchesSearch).toList(),
    };

    final sectionLabel = switch (_tab) {
      'Thêm bạn' => 'THÊM BẠN BÈ',
      'Tất cả' => 'TẤT CẢ BẠN BÈ — ${shownList.length}',
      'Đang theo dõi & Lời mời' =>
        'ĐANG THEO DÕI & LỜI MỜI — ${shownList.length}',
      _ => 'BẠN BÈ TRỰC TUYẾN — ${shownList.length}',
    };

    final filters = [
      ('Trực tuyến', Icons.circle, onlineFriends.length),
      ('Tất cả bạn bè', Icons.people_outline_rounded, allFriends.length),
      (
        'Đang theo dõi',
        Icons.person_add_alt_rounded,
        pendingMembers.length,
      ),
      ('Thêm bạn mới', Icons.person_add_alt_1_rounded, 0),
    ];
    return Row(
      children: [
        ClipRRect(
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(16)),
          child: Container(
            width: 224,
            decoration: BoxDecoration(
              color: p.isGlass
                  ? p.surface.withValues(alpha: 0.55)
                  : (p.isLight
                        ? p.surface.withValues(alpha: 0.55)
                        : const Color(0xFF080808)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
              ),
              border: Border(
                top: BorderSide(color: p.border),
                left: BorderSide(color: p.border),
                right: BorderSide(color: p.border),
              ),
            ),
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                child: Text(
                  'Bạn bè',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
              ),
              for (var i = 0; i < filters.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: SpyHoverImpact(
                    scale: 1.015,
                    glowColor: p.accent,
                    glowAlpha: 0.08,
                    glowBlur: 7,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      onTap: () => _selectTabIndex(i),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: _filter == i
                              ? (p.isLight
                                    ? p.surfaceElevated
                                    : const Color(0xFF151520))
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            if (i == 0)
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF10B981),
                                  shape: BoxShape.circle,
                                ),
                              )
                            else
                              Icon(filters[i].$2, size: 15, color: p.textMuted),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                filters[i].$1,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: _filter == i
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: _filter == i
                                      ? p.textPrimary
                                      : p.textSecondary,
                                ),
                              ),
                            ),
                            Text(
                              '${filters[i].$3}',
                              style: TextStyle(
                                fontSize: 10,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'TIN NHẮN TRỰC TIẾP',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: p.textMuted,
                  ),
                ),
              ),
              if (_dmThreads.isNotEmpty) ...[
                const SizedBox(height: 6),
                for (final friendName in _dmThreads.keys)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    child: InkWell(
                      onTap: () => _openDm(friendName),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: _activeDmFriend == friendName
                              ? p.surfaceElevated
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 10,
                              backgroundColor:
                                  p.accent.withValues(alpha: 0.2),
                              child: Text(
                                friendName.isEmpty
                                    ? '?'
                                    : friendName[0].toUpperCase(),
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                friendName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        ),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.isGlass
                  ? p.background
                  : (p.isLight ? p.background : const Color(0xFF0A0A0F)),
              border: Border(top: BorderSide(color: p.border)),
            ),
            child: Column(
              children: [
                Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.border)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.people_alt_rounded,
                        size: 16,
                        color: p.accent,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Bạn bè',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        height: 16,
                        width: 1,
                        color: p.borderStrong,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final tab in [
                                'Trực tuyến',
                                'Tất cả',
                                'Đang theo dõi & Lời mời',
                              ]) ...[
                                SpyHoverImpact(
                                  scale: 1.02,
                                  glowColor: p.accent,
                                  glowAlpha: 0.08,
                                  glowBlur: 7,
                                  borderRadius: BorderRadius.circular(999),
                                  child: InkWell(
                                    onTap: () => _selectTabName(tab),
                                    borderRadius: BorderRadius.circular(999),
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 140,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _tab == tab
                                            ? (p.isLight
                                                  ? p.surfaceElevated
                                                  : const Color(0xFF23232E))
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        border: Border.all(
                                          color: _tab == tab
                                              ? p.borderStrong
                                              : Colors.transparent,
                                        ),
                                      ),
                                      child: Text(
                                        tab,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: _tab == tab
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: _tab == tab
                                              ? p.textPrimary
                                              : p.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              SpyHoverImpact(
                                scale: 1.02,
                                glowColor: p.accent,
                                glowAlpha: 0.1,
                                glowBlur: 8,
                                borderRadius: BorderRadius.circular(999),
                                child: InkWell(
                                  onTap: () => _selectTabName('Thêm bạn'),
                                  borderRadius: BorderRadius.circular(999),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _tab == 'Thêm bạn'
                                          ? p.accent
                                          : p.accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: p.accent.withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: Text(
                                      'Thêm bạn',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: _tab == 'Thêm bạn'
                                            ? p.onAccent
                                            : p.accent,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 190,
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.search_rounded,
                              size: 14,
                              color: p.textMuted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: _searchFriendsCtrl,
                                onChanged: (v) =>
                                    setState(() => _searchQuery = v),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  isCollapsed: true,
                                  border: InputBorder.none,
                                  hintText: 'Tìm bạn bè...',
                                  hintStyle: TextStyle(
                                    fontSize: 11.5,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                            ),
                            if (_searchQuery.isNotEmpty)
                              InkWell(
                                onTap: () {
                                  _searchFriendsCtrl.clear();
                                  setState(() => _searchQuery = '');
                                },
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 13,
                                  color: p.textMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _activeDmFriend != null
                            ? _buildDmConversation(p, _activeDmFriend!)
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      14,
                                      16,
                                      10,
                                    ),
                                    child: Text(
                                      sectionLabel,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.7,
                                        color: p.textMuted,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _tab == 'Thêm bạn'
                                        ? _buildAddFriendTab(c, p, others)
                                        : shownList.isEmpty
                                        ? Center(
                                            child: Padding(
                                              padding: const EdgeInsets.all(24),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 56,
                                                    height: 56,
                                                    decoration: BoxDecoration(
                                                      color: p.accent
                                                          .withValues(
                                                            alpha: 0.12,
                                                          ),
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                        color: p.accent
                                                            .withValues(
                                                              alpha: 0.35,
                                                            ),
                                                      ),
                                                    ),
                                                    alignment: Alignment.center,
                                                    child: Icon(
                                                      Icons
                                                          .people_outline_rounded,
                                                      size: 26,
                                                      color: p.accent,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 14),
                                                  Text(
                                                    _tab ==
                                                            'Đang theo dõi & Lời mời'
                                                        ? 'Chưa có lời mời kết bạn nào'
                                                        : 'Chưa có bạn bè nào trực tuyến',
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: p.textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 5),
                                                  Text(
                                                    'Kết nối với bạn bè để cùng nghe nhạc và trò chuyện trong Spy Jam.',
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: p.textMuted,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 16),
                                                  FilledButton.icon(
                                                    onPressed: () =>
                                                        _selectTabName(
                                                          'Thêm bạn',
                                                        ),
                                                    style: FilledButton.styleFrom(
                                                      backgroundColor: p.accent,
                                                      foregroundColor:
                                                          p.onAccent,
                                                      shape:
                                                          const StadiumBorder(),
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 18,
                                                            vertical: 10,
                                                          ),
                                                    ),
                                                    icon: const Icon(
                                                      Icons.person_add_rounded,
                                                      size: 16,
                                                    ),
                                                    label: const Text(
                                                      'Thêm bạn mới',
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          )
                                        : ListView.separated(
                                            padding: const EdgeInsets.fromLTRB(
                                              16,
                                              4,
                                              16,
                                              16,
                                            ),
                                            itemCount: shownList.length,
                                            separatorBuilder: (_, _) =>
                                                const SizedBox(height: 8),
                                            itemBuilder: (context, idx) =>
                                                _buildMemberFriendCard(
                                                  c,
                                                  p,
                                                  shownList[idx],
                                                ),
                                          ),
                                  ),
                                ],
                              ),
                      ),
                      Container(
                        width: 224,
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                        decoration: BoxDecoration(
                          border: Border(left: BorderSide(color: p.border)),
                        ),
                        child: Builder(
                          builder: (context) {
                            final selfId = c.effectivePresenceUserId;
                            final seenActiveIds = <String>{};
                            final activeItems =
                                <
                                  ({
                                    String name,
                                    String? avatar,
                                    String status,
                                    String activity,
                                  })
                                >[];
                            for (final m in c.spyMembers) {
                              if (!m.isOnline) continue;
                              if (selfId.isNotEmpty && m.id == selfId) continue;
                              if (!seenActiveIds.add(m.id)) continue;
                              final peer = c.peerPresenceFor(
                                m.id,
                                username: m.username,
                              );
                              final activity =
                                  (peer?.listening?.isNotEmpty == true)
                                  ? '🎵 Đang nghe: ${peer!.listening}'
                                  : ((m.thought?.isNotEmpty == true)
                                        ? m.thought!
                                        : 'Đang trực tuyến trên Spytify');
                              activeItems.add((
                                name: m.displayName,
                                avatar: m.avatarUrl ?? peer?.avatarUrl,
                                status: c.memberStatusFor(
                                  m.id,
                                  username: m.username,
                                ),
                                activity: activity,
                              ));
                            }
                            for (final peer in c.onlinePeers) {
                              if (selfId.isNotEmpty && peer.id == selfId) {
                                continue;
                              }
                              if (!seenActiveIds.add(peer.id)) continue;
                              final label = peer.displayName.isNotEmpty
                                  ? peer.displayName
                                  : (peer.username.isNotEmpty
                                        ? peer.username
                                        : 'Spytify User');
                              final activity =
                                  (peer.listening?.isNotEmpty == true)
                                  ? '🎵 Đang nghe: ${peer.listening}'
                                  : ((peer.thought?.isNotEmpty == true)
                                        ? peer.thought!
                                        : 'Đang trực tuyến trên Spytify');
                              activeItems.add((
                                name: label,
                                avatar: peer.avatarUrl,
                                status: peer.status,
                                activity: activity,
                              ));
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'ĐANG HOẠT ĐỘNG',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                    color: p.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                if (activeItems.isEmpty)
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: p.surface,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: Column(
                                      children: [
                                        Text(
                                          'Chưa có ai đang hoạt động',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Khi bạn bè nghe nhạc, cập nhật suy nghĩ hoặc tham gia phòng thoại, hoạt động của họ sẽ hiển thị tại đây.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            height: 1.45,
                                            color: p.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  Expanded(
                                    child: ListView.separated(
                                      itemCount: activeItems.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 8),
                                      itemBuilder: (_, idx) {
                                        final item = activeItems[idx];
                                        final dotColor = switch (item.status) {
                                          'idle' => const Color(0xFFF59E0B),
                                          'dnd' => const Color(0xFFEF4444),
                                          _ => const Color(0xFF10B981),
                                        };
                                        return InkWell(
                                          onTap: () => _openDm(item.name),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          child: Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(10),
                                            decoration: BoxDecoration(
                                              color: p.surface,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: p.border,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    Container(
                                                      width: 30,
                                                      height: 30,
                                                      decoration: BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color:
                                                            p.surfaceElevated,
                                                        border: Border.all(
                                                          color: p.border,
                                                        ),
                                                      ),
                                                      clipBehavior:
                                                          Clip.antiAlias,
                                                      alignment:
                                                          Alignment.center,
                                                      child:
                                                          _buildSpyJamAvatarImage(
                                                            item.avatar,
                                                            size: 30,
                                                            fallback: Text(
                                                              item.name.isEmpty
                                                                  ? '?'
                                                                  : item.name[0]
                                                                        .toUpperCase(),
                                                              style: TextStyle(
                                                                fontSize: 11,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: p.accent,
                                                              ),
                                                            ),
                                                          ),
                                                    ),
                                                    Positioned(
                                                      right: -1,
                                                      bottom: -1,
                                                      child: Container(
                                                        width: 9,
                                                        height: 9,
                                                        decoration:
                                                            BoxDecoration(
                                                              color: dotColor,
                                                              shape: BoxShape
                                                                  .circle,
                                                              border: Border.all(
                                                                color:
                                                                    p.surface,
                                                                width: 1.5,
                                                              ),
                                                            ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(width: 9),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        item.name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: p.textPrimary,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 1),
                                                      Text(
                                                        item.activity,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          color:
                                                              p.textSecondary,
                                                        ),
                                                      ),
                                                    ],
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
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDmConversation(SpyPalette p, String friend) {
    final c = widget.controller;
    final messages = _dmThreads[friend] ?? const [];
    SpyJamMember? matchedMember;
    final fLower = friend.trim().toLowerCase();
    for (final m in c.spyMembers) {
      if (m.displayName.trim().toLowerCase() == fLower ||
          m.username.trim().toLowerCase() == fLower) {
        matchedMember = m;
        break;
      }
    }
    final handle = (matchedMember?.username.trim().isNotEmpty ?? false)
        ? matchedMember!.username.trim().replaceFirst('@', '')
        : friend.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final friendOnline = matchedMember != null
        ? (matchedMember.isOnline ||
              c.isUserOnline(
                matchedMember.id,
                username: matchedMember.username,
              ))
        : c.isUserOnline('', username: handle);
    final isCallingDm = c.inVoiceCall && c.voiceRoomName == 'DM · $friend';
    final opaqueMenuBg = p.isLight ? Colors.white : const Color(0xFF14161F);
    final selfName = c.authSession.displayName.trim().isNotEmpty
        ? c.authSession.displayName.trim()
        : 'Bạn';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: p.isLight ? p.surface : const Color(0xFF0E0F15),
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            children: [
              InkWell(
                onTap: () => setState(() => _activeDmFriend = null),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.arrow_back_rounded,
                        size: 14,
                        color: p.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Bạn bè',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(shape: BoxShape.circle),
                clipBehavior: Clip.antiAlias,
                child: _buildSpyJamAvatarImage(
                  matchedMember?.avatarUrl,
                  size: 34,
                  fallback: ColoredBox(
                    color: p.accent.withValues(alpha: 0.2),
                    child: Center(
                      child: Text(
                        friend.isEmpty ? '?' : friend[0].toUpperCase(),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: p.accent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            friend,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '@$handle',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: friendOnline
                                ? const Color(0xFF10B981)
                                : p.textMuted,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          friendOnline ? 'Trực tuyến' : 'Ngoại tuyến',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: friendOnline
                                ? const Color(0xFF34D399)
                                : p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!isCallingDm)
                IconButton(
                  tooltip: 'Gọi thoại',
                  onPressed: () => c.startDmPrivateCall(
                    friendName: friend,
                    member: matchedMember,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: Icon(
                    Icons.call_outlined,
                    size: 17,
                    color: p.textSecondary,
                  ),
                ),
              const SizedBox(width: 2),
              IconButton(
                tooltip: 'Thành viên',
                onPressed: () {},
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: Icon(
                  Icons.people_outline_rounded,
                  size: 17,
                  color: p.textSecondary,
                ),
              ),
              IconButton(
                tooltip: 'Tin nhắn đã ghim',
                onPressed: () => _showPinnedMessagesDialog(context, c, p),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: Icon(
                  Icons.push_pin_outlined,
                  size: 17,
                  color: p.textSecondary,
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Cài đặt đoạn chat',
                color: opaqueMenuBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: p.borderStrong),
                ),
                icon: Icon(
                  Icons.settings_outlined,
                  size: 17,
                  color: p.textSecondary,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onSelected: (value) {
                  if (value == 'clear') {
                    setState(() => _dmThreads[friend]?.clear());
                  } else if (value != '_hdr') {
                    setState(() => _autoDeleteMode = value);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    enabled: false,
                    height: 30,
                    child: Text(
                      'Cài đặt đoạn chat',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const PopupMenuDivider(height: 6),
                  PopupMenuItem(
                    enabled: false,
                    height: 24,
                    child: Text(
                      'Tự động hủy tin nhắn',
                      style: TextStyle(fontSize: 10.5, color: p.textMuted),
                    ),
                  ),
                  for (final opt in const [
                    'Tắt (Giữ vĩnh viễn)',
                    'Tự hủy tức thì (30 giây)',
                    'Tự hủy sau 6 tiếng',
                    'Tự hủy sau 12 tiếng',
                    'Tự hủy sau 24 tiếng (1 ngày)',
                  ])
                    PopupMenuItem(
                      value: opt,
                      height: 34,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              opt,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _autoDeleteMode == opt
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          if (_autoDeleteMode == opt)
                            Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: p.accent,
                            ),
                        ],
                      ),
                    ),
                  const PopupMenuDivider(height: 8),
                  PopupMenuItem(
                    value: 'clear',
                    height: 36,
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 15,
                          color: p.danger,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Xóa toàn bộ tin nhắn',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (isCallingDm)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            decoration: BoxDecoration(
              color: p.isLight ? p.surfaceElevated : const Color(0xFF0A0B10),
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Column(
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF10B981),
                              width: 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFF10B981,
                                ).withValues(alpha: 0.28),
                                blurRadius: 14,
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: _buildSpyJamAvatarImage(
                              c.profileAvatarPath,
                              size: 66,
                              fallback: ColoredBox(
                                color: p.accent.withValues(alpha: 0.2),
                                child: Center(
                                  child: Text(
                                    selfName.substring(0, 1).toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: p.accent,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_dmCameraOn) ...[
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: p.accent.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Text(
                              'CAM',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: p.accent,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          selfName,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 28),
                    Column(
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFFF59E0B),
                              width: 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFFF59E0B,
                                ).withValues(alpha: 0.28),
                                blurRadius: 14,
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: _buildSpyJamAvatarImage(
                              matchedMember?.avatarUrl,
                              size: 66,
                              fallback: ColoredBox(
                                color: const Color(
                                  0xFFF59E0B,
                                ).withValues(alpha: 0.2),
                                child: Center(
                                  child: Text(
                                    friend.isEmpty
                                        ? '?'
                                        : friend[0].toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFFBBF24),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          friend,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.isLight
                            ? p.surface
                            : const Color(0xFF151722),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: c.micMuted ? 'Bật mic' : 'Tắt mic',
                            onPressed: c.toggleMicMute,
                            icon: Icon(
                              c.micMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_none_rounded,
                              size: 17,
                              color: c.micMuted ? p.danger : p.textPrimary,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Tai nghe',
                            onPressed: c.toggleRadioBotMute,
                            icon: Icon(
                              c.radioBotMuted
                                  ? Icons.headset_off_rounded
                                  : Icons.headphones_outlined,
                              size: 17,
                              color: c.radioBotMuted
                                  ? p.danger
                                  : p.textPrimary,
                            ),
                          ),
                          IconButton(
                            tooltip: _dmCameraOn ? 'Tắt Camera' : 'Bật Camera',
                            onPressed: () =>
                                setState(() => _dmCameraOn = !_dmCameraOn),
                            icon: Icon(
                              _dmCameraOn
                                  ? Icons.videocam_rounded
                                  : Icons.videocam_off_outlined,
                              size: 17,
                              color: _dmCameraOn ? p.accent : p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.isLight
                            ? p.surface
                            : const Color(0xFF151722),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Chia sẻ màn hình',
                            onPressed: () =>
                                showScreenSharePickerDialog(context, c, p),
                            icon: Icon(
                              Icons.desktop_windows_outlined,
                              size: 17,
                              color: p.textPrimary,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Cài đặt Thoại & Video',
                            onPressed: () =>
                                showVoiceVideoSettingsDialog(context, c, p),
                            icon: Icon(
                              Icons.tune_rounded,
                              size: 17,
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Tooltip(
                      message: 'Kết thúc gọi',
                      child: Material(
                        color: p.danger,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => c.toggleVoiceCall(),
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(
                              Icons.call_end_rounded,
                              size: 19,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: p.isLight
                                ? p.surfaceElevated
                                : const Color(0xFF171923),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 21,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Bắt đầu cuộc trò chuyện với $friend!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Gửi lời chào hoặc chia sẻ bài hát bạn đang nghe cho @$handle.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: messages.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, idx) {
              final m = messages[idx];
              final isMe = m.sender == 'Bạn';
              return Align(
                alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isMe
                          ? p.accent.withValues(alpha: 0.16)
                          : p.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isMe
                            ? p.accent.withValues(alpha: 0.4)
                            : p.border,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              m.sender,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: isMe ? p.accent : p.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              m.time,
                              style: TextStyle(
                                fontSize: 9.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          m.text,
                          style: TextStyle(fontSize: 12, color: p.textPrimary),
                        ),
                        Builder(
                          builder: (ctx) {
                            final dmImg = _extractChatImageUrl(m.text);
                            if (dmImg == null) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 320,
                                  maxHeight: 200,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.network(
                                    dmImg,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        const SizedBox.shrink(),
                                  ),
                                ),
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
        if (c.dmCallHistoryFor(friend).isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final log in c.dmCallHistoryFor(friend).reversed.take(3))
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            log.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          log.time,
                          style: TextStyle(fontSize: 10, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: p.isLight ? p.surface : const Color(0xFF0D0D12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
              Builder(
                builder: (btnCtx) => IconButton(
                  tooltip: 'Đính kèm',
                  onPressed: () async {
                    final choice = await showSpyAnchoredPopover<String>(
                      anchorContext: btnCtx,
                      palette: p,
                      openUpward: true,
                      minWidth: 210,
                      items: const [
                        SpyPopoverItem<String>(
                          value: 'Tải Lên Tệp',
                          label: 'Tải Lên Tệp',
                          icon: Icons.upload_file_rounded,
                        ),
                        SpyPopoverItem<String>(
                          value: 'Gửi Ảnh',
                          label: 'Gửi Ảnh',
                          icon: Icons.image_outlined,
                        ),
                        SpyPopoverItem<String>(
                          value: 'Chia sẻ Album',
                          label: 'Chia sẻ Album',
                          icon: Icons.album_outlined,
                        ),
                      ],
                    );
                    if (!mounted || choice == null) return;
                    if (choice == 'Chia sẻ Album') {
                      await _showShareAlbumPicker(
                        context,
                        c,
                        p,
                        onPick: (alb) {
                          _dmCtrl.text =
                              '💿 Album: ${alb.name} (${alb.trackCount} bài)';
                          _sendDm();
                        },
                      );
                    } else if (choice == 'Gửi Ảnh') {
                      final path = await Win32Bridge.pickImageFile();
                      if (path != null && path.isNotEmpty) {
                        final fileName = path.split(RegExp(r'[/\\]')).last;
                        final cdnUrl = await c.uploadImageToR2(
                          folder: 'chat',
                          scope: 'dm',
                          filePath: path,
                        );
                        _dmCtrl.text = cdnUrl != null
                            ? '🖼️ $cdnUrl'
                            : '🖼️ [Ảnh] $fileName';
                        _sendDm();
                      }
                    } else if (choice == 'Tải Lên Tệp') {
                      final path = await Win32Bridge.pickAudioFile();
                      if (path != null && path.isNotEmpty) {
                        final fileName = path.split(RegExp(r'[/\\]')).last;
                        final cdnUrl = await c.uploadFileToR2(
                          scope: 'dm',
                          filePath: path,
                        );
                        _dmCtrl.text = cdnUrl != null
                            ? '📎 $fileName — $cdnUrl'
                            : '📎 [Tệp] $fileName';
                      }
                    }
                  },
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: Icon(Icons.add_rounded, size: 18, color: p.textMuted),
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
                          scope: 'dm',
                          onUploaded: (url) {
                            _dmCtrl.text = '🖼️ $url';
                            _sendDm();
                          },
                        ),
                      );
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    controller: _dmCtrl,
                    onSubmitted: (_) => _sendDm(),
                    style: TextStyle(fontSize: 13, color: p.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Nhắn @$handle',
                      hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Gửi tin nhắn',
                onPressed: _sendDm,
                iconSize: 18,
                color: p.accent,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
        ),
      ],
    );
  }
}

class _VoiceDockCircle extends StatelessWidget {
  const _VoiceDockCircle({
    required this.palette,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  final SpyPalette palette;
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final bg = danger
        ? p.danger.withValues(alpha: 0.18)
        : (active ? p.accent.withValues(alpha: 0.18) : p.surfaceElevated);
    final fg = danger ? p.danger : (active ? p.accent : p.textPrimary);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: Border.all(
              color: danger
                  ? p.danger.withValues(alpha: 0.4)
                  : (active ? p.accent.withValues(alpha: 0.4) : p.border),
            ),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 17, color: fg),
        ),
      ),
    );
  }
}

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
                            style: TextStyle(fontSize: 11.5, color: p.textMuted),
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
                              color: const Color(0xFF10B981).withValues(
                                alpha: 0.16,
                              ),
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
    builder: (_) => _CreateVoiceOrRadioDialog(
      controller: controller,
      palette: p,
    ),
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
      customStreamUrl:
          (_isRadio && _selectedBotId == 'custom') ? _urlCtrl.text.trim() : null,
      customStreamTitle:
          (_isRadio && _selectedBotId == 'custom') ? _titleCtrl.text.trim() : null,
      customBackupStreams:
          (_isRadio && _selectedBotId == 'custom') ? backups : const [],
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
                      _isRadio
                          ? 'Tạo trạm Radio 24/24'
                          : 'Tạo phòng thoại mới',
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

Widget _buildSelfVoiceCard(
  SpyPalette p,
  FerrumController c,
  String selfName,
) {
  return AspectRatio(
    aspectRatio: 16 / 9,
    child: Container(
      decoration: BoxDecoration(
        color: p.isLight ? p.surface : const Color(0xFF20222A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: c.micMuted ? p.border : p.accent.withValues(alpha: 0.35),
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: Container(
              width: 88,
              height: 88,
              decoration: const BoxDecoration(shape: BoxShape.circle),
              clipBehavior: Clip.antiAlias,
              child: _buildSpyJamAvatarImage(
                c.profileAvatarPath,
                size: 88,
                fallback: ColoredBox(
                  color: p.accent.withValues(alpha: 0.22),
                  child: Center(
                    child: Text(
                      selfName.substring(0, 1).toUpperCase(),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: p.accent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$selfName (Bạn)',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  if (c.micMuted) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.mic_off_rounded, size: 12, color: p.danger),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _RadioBotVoiceCard extends StatelessWidget {
  const _RadioBotVoiceCard({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = palette;
    final botName = c.activeRadioBotName ?? 'DJ Bot';
    final streamTitle = c.activeRadioStreamTitle ?? 'Radio 24/24';
    final avatar = c.activeRadioBotAvatar;
    final vol = c.radioBotMuted ? 0.0 : c.radioBotVolume;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (d) => _showDiscordEntityContextMenu(
        context,
        globalPosition: d.globalPosition,
        controller: c,
        palette: p,
        id: c.activeRadioChannelId ?? 'bot_radio',
        displayName: botName,
        isBot: true,
        inVoice: true,
        isStationBot: c.activeRadioIsStation,
      ),
      child: AspectRatio(
        aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: p.isLight ? p.surface : const Color(0xFF171A24),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: c.radioBotMuted
                ? p.border
                : const Color(0xFF10B981).withValues(alpha: 0.55),
            width: 1.5,
          ),
        ),
        child: Stack(
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 70,
                      height: 70,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: c.radioBotMuted
                              ? p.borderStrong
                              : const Color(0xFF10B981),
                          width: 2.2,
                        ),
                      ),
                      child: ClipOval(
                        child: _buildSpyJamAvatarImage(
                          avatar,
                          size: 64,
                          fallback: ColoredBox(
                            color: const Color(0xFF10B981).withValues(
                              alpha: 0.18,
                            ),
                            child: const Icon(
                              Icons.graphic_eq_rounded,
                              size: 28,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text(
                        streamTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        botName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'DJ',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF34D399),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Tooltip(
                      message: c.radioBotScreenSharing
                          ? 'Tắt chia sẻ màn hình Bot'
                          : 'Yêu cầu Bot chia sẻ màn hình',
                      child: InkWell(
                        onTap: c.toggleRadioBotScreenShare,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            c.radioBotScreenSharing
                                ? Icons.stop_screen_share_outlined
                                : Icons.screen_share_outlined,
                            size: 14,
                            color: c.radioBotScreenSharing
                                ? const Color(0xFFF87171)
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: c.toggleRadioBotMute,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          c.radioBotMuted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 14,
                          color: c.radioBotMuted
                              ? p.danger
                              : const Color(0xFF34D399),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 66,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 5,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 9,
                          ),
                        ),
                        child: Slider(
                          value: vol,
                          min: 0,
                          max: 1,
                          activeColor: const Color(0xFF10B981),
                          inactiveColor: Colors.white24,
                          onChanged: c.setRadioBotVolume,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

Widget _buildAudienceStrip(
  SpyPalette p,
  FerrumController c,
  String selfName, {
  bool botSharing = false,
}) {
  final botActive = c.isRadioBotActive;
  final botName = c.activeRadioBotName ?? 'DJ Bot';
  return SizedBox(
    height: 76,
    child: Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 168,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.isLight ? p.surface : const Color(0xFF1A1D27),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: botSharing
                      ? p.border
                      : const Color(0xFFDC2626).withValues(alpha: 0.6),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: ClipOval(
                      child: _buildSpyJamAvatarImage(
                        c.profileAvatarPath,
                        size: 36,
                        fallback: ColoredBox(
                          color: p.accent.withValues(alpha: 0.2),
                          child: Center(
                            child: Text(
                              selfName.substring(0, 1).toUpperCase(),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: p.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selfName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        if (!botSharing)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'LIVE',
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          )
                        else
                          Text(
                            'Đang xem',
                            style: TextStyle(
                              fontSize: 9.5,
                              color: p.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (botActive) ...[
              const SizedBox(width: 10),
              Container(
                width: 184,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: p.isLight ? p.surface : const Color(0xFF171A24),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: botSharing
                        ? const Color(0xFFDC2626).withValues(alpha: 0.65)
                        : (c.radioBotMuted
                              ? p.border
                              : const Color(0xFF10B981).withValues(alpha: 0.5)),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: ClipOval(
                        child: _buildSpyJamAvatarImage(
                          c.activeRadioBotAvatar,
                          size: 36,
                          fallback: ColoredBox(
                            color: const Color(
                              0xFF10B981,
                            ).withValues(alpha: 0.18),
                            child: const Icon(
                              Icons.graphic_eq_rounded,
                              size: 16,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            botName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'DJ',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF34D399),
                                ),
                              ),
                              if (botSharing) ...[
                                const SizedBox(width: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDC2626),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'LIVE',
                                    style: TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: c.radioBotMuted
                          ? 'Bật tiếng bot'
                          : 'Tắt tiếng bot',
                      onPressed: c.toggleRadioBotMute,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      iconSize: 15,
                      color: c.radioBotMuted
                          ? p.danger
                          : const Color(0xFF34D399),
                      icon: Icon(
                        c.radioBotMuted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _BotLiveScreenShareView extends StatefulWidget {
  const _BotLiveScreenShareView({
    required this.controller,
    required this.palette,
    required this.onStopShare,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final VoidCallback onStopShare;

  @override
  State<_BotLiveScreenShareView> createState() =>
      _BotLiveScreenShareViewState();
}

class _BotLiveScreenShareViewState extends State<_BotLiveScreenShareView> {
  WebviewController? _webview;
  bool _webviewReady = false;
  String? _loadedVideoId;
  String? _errorMsg;

  bool get _supportsWebview =>
      !kIsWeb && Platform.isWindows && widget.controller.rustReady;

  String? get _videoId => YoutubeVideoResolver.extractVideoId(
    widget.controller.activeRadioStreamUrl ?? '',
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    if (_supportsWebview) {
      _initWebview();
    }
  }

  Future<void> _initWebview() async {
    final wv = WebviewController();
    _webview = wv;
    try {
      await wv.initialize();
      await wv.setBackgroundColor(const Color(0xFF000000));
      await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      if (!mounted) {
        unawaited(wv.dispose());
        return;
      }
      setState(() => _webviewReady = true);
      await _loadActiveStream();
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = 'Không thể khởi tạo WebView2: $e');
      }
    }
  }

  void _onControllerChanged() {
    if (!_supportsWebview || !_webviewReady || !mounted) return;
    if (_videoId != _loadedVideoId) {
      unawaited(_loadActiveStream());
    }
  }

  Future<void> _loadActiveStream() async {
    final vid = _videoId;
    final wv = _webview;
    if (wv == null || !_webviewReady) return;
    _loadedVideoId = vid;
    if (vid == null) {
      if (mounted) {
        setState(() => _errorMsg = 'Nguồn phát hiện tại không phải YouTube Live.');
      }
      return;
    }
    if (mounted && _errorMsg != null) {
      setState(() => _errorMsg = null);
    }
    try {
      final url = await YoutubeEmbedServer.instance.embedUrl(
        videoId: vid,
        startSec: 0,
        muted: true,
        showControls: false,
      );
      if (!mounted || _loadedVideoId != vid) return;
      await wv.loadUrl(url);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = 'Lỗi tải hình ảnh luồng live: $e');
      }
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    final wv = _webview;
    _webview = null;
    if (wv != null) {
      unawaited(wv.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final c = widget.controller;
    final botName = c.activeRadioBotName ?? 'DJ Bot';
    final streamTitle = c.activeRadioStreamTitle ?? 'Radio 24/7';
    final wv = _webview;

    return Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0B0C10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.55),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.48),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              if (_supportsWebview &&
                  _webviewReady &&
                  wv != null &&
                  _loadedVideoId != null &&
                  _errorMsg == null)
                Positioned.fill(child: Webview(wv))
              else
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF10B981),
                            width: 2,
                          ),
                        ),
                        child: ClipOval(
                          child: _buildSpyJamAvatarImage(
                            c.activeRadioBotAvatar,
                            size: 66,
                            fallback: ColoredBox(
                              color: const Color(0xFF10B981).withValues(
                                alpha: 0.16,
                              ),
                              child: const Icon(
                                Icons.graphic_eq_rounded,
                                size: 30,
                                color: Color(0xFF34D399),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _errorMsg ?? streamTitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              Positioned(
                left: 12,
                top: 12,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.circle,
                            size: 7,
                            color: Colors.white,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'LIVE',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.68),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Text(
                        '$botName · $streamTitle',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 12,
                top: 12,
                child: InkWell(
                  onTap: widget.onStopShare,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626).withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.stop_screen_share_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Tắt chia sẻ',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveScreenShareView extends StatefulWidget {
  const _LiveScreenShareView({
    required this.controller,
    required this.palette,
    required this.selfName,
    required this.onStopShare,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String selfName;
  final VoidCallback onStopShare;

  @override
  State<_LiveScreenShareView> createState() => _LiveScreenShareViewState();
}

class _LiveScreenShareViewState extends State<_LiveScreenShareView> {
  Timer? _timer;
  Uint8List? _frameBytes;
  String? _errorMessage;
  bool _inFlight = false;
  int _activeFps = 30;
  String _activeSourceId = 'screen:0';
  String _activeResolution = '1080p';

  @override
  void initState() {
    super.initState();
    _syncConfigAndRestart();
  }

  @override
  void didUpdateWidget(covariant _LiveScreenShareView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final c = widget.controller;
    if (c.screenShareFps != _activeFps ||
        c.screenShareSourceId != _activeSourceId ||
        c.screenShareResolution != _activeResolution) {
      _syncConfigAndRestart();
    }
  }

  void _syncConfigAndRestart() {
    _timer?.cancel();
    _timer = null;
    final c = widget.controller;
    _activeFps = c.screenShareFps;
    _activeSourceId = c.screenShareSourceId;
    _activeResolution = c.screenShareResolution;
    if (!c.rustReady || kIsWeb || !Platform.isWindows) {
      _errorMessage =
          'Chia sẻ màn hình chỉ hỗ trợ trên Windows (cần nạp lõi Rust).';
      return;
    }
    final intervalMs = (1000 / _activeFps).round().clamp(16, 120);
    _captureOnce();
    _timer = Timer.periodic(
      Duration(milliseconds: intervalMs),
      (_) => _captureOnce(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  Future<void> _captureOnce() async {
    if (_inFlight || !mounted || !widget.controller.rustReady) return;
    final c = widget.controller;
    if (c.screenShareFps != _activeFps ||
        c.screenShareSourceId != _activeSourceId ||
        c.screenShareResolution != _activeResolution) {
      _syncConfigAndRestart();
      return;
    }
    _inFlight = true;
    try {
      final maxWidth = _activeResolution == '720p' ? 1280 : 1920;
      final bytes = await rust.captureScreenFrame(
        maxWidth: maxWidth,
        sourceId: _activeSourceId,
      );
      if (!mounted) return;
      setState(() {
        _frameBytes = bytes;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      _inFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final c = widget.controller;
    return Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0B0C10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.danger.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.48),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
              children: [
                if (_frameBytes != null)
                  Positioned.fill(
                    child: Image.memory(
                      _frameBytes!,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  )
                else if (_errorMessage != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.desktop_access_disabled_rounded,
                            size: 36,
                            color: p.danger,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: p.accent,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Đang khởi tạo chia sẻ màn hình...',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                Positioned(
                  left: 12,
                  top: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.fiber_manual_record,
                          size: 9,
                          color: Colors.white,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'LIVE · Đang chia sẻ màn hình',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: FilledButton.icon(
                    onPressed: widget.onStopShare,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.black.withValues(alpha: 0.72),
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.stop_screen_share_rounded, size: 14),
                    label: const Text(
                      'Dừng chia sẻ',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '${c.screenShareSourceTitle} · ${c.screenShareResolution} · ${c.screenShareFps}fps',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (c.micMuted) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.mic_off_rounded,
                            size: 12,
                            color: p.danger,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    );
  }
}

class _WatchPartyPlayerCard extends StatefulWidget {
  const _WatchPartyPlayerCard({
    required this.controller,
    required this.palette,
    required this.onClose,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final VoidCallback onClose;

  @override
  State<_WatchPartyPlayerCard> createState() => _WatchPartyPlayerCardState();
}

class _WatchPartyPlayerCardState extends State<_WatchPartyPlayerCard> {
  final TextEditingController _urlCtrl = TextEditingController();
  WebviewController? _webview;
  bool _webviewReady = false;
  bool _loading = false;
  String? _videoId;
  String? _statusMsg;

  bool get _supportsWebview =>
      !kIsWeb && Platform.isWindows && widget.controller.rustReady;

  @override
  void initState() {
    super.initState();
    _videoId = _currentTrackVideoId();
    if (_supportsWebview) {
      unawaited(_initWebview());
    }
  }

  Future<void> _initWebview() async {
    final wv = WebviewController();
    _webview = wv;
    try {
      await wv.initialize();
      await wv.setBackgroundColor(Colors.black);
      await wv.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      if (!mounted) {
        await wv.dispose();
        return;
      }
      setState(() => _webviewReady = true);
      if (_videoId != null) {
        await _loadVideo(_videoId!);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusMsg = 'Không khởi tạo được WebView2: $e');
      }
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    final wv = _webview;
    _webview = null;
    if (wv != null) {
      unawaited(wv.dispose());
    }
    super.dispose();
  }

  String? _currentTrackVideoId() {
    final c = widget.controller;
    final s = c.snapshot;
    if (!s.hasTrack || s.source.toLowerCase() != 'youtube') return null;
    return YoutubeVideoResolver.extractVideoId(s.trackId) ??
        (s.coverArt != null
            ? YoutubeVideoResolver.extractVideoId(s.coverArt!)
            : null);
  }

  Future<void> _loadVideo(String vid) async {
    setState(() {
      _videoId = vid;
      _loading = true;
      _statusMsg = null;
    });
    final wv = _webview;
    if (wv == null || !_webviewReady) {
      setState(() => _loading = false);
      return;
    }
    try {
      final url = await YoutubeEmbedServer.instance.embedUrl(
        videoId: vid,
        startSec: 0,
        muted: false,
        showControls: true,
      );
      await wv.loadUrl(url);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = 'Đang phát video ($vid)';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = 'Lỗi tải video: $e';
      });
    }
  }

  void _submitUrl() {
    final raw = _urlCtrl.text.trim();
    final vid = YoutubeVideoResolver.extractVideoId(raw);
    if (vid == null) {
      setState(
        () => _statusMsg = 'Link hoặc ID YouTube không hợp lệ (ví dụ: https://youtu.be/dQw4w9WgXcQ).',
      );
      return;
    }
    unawaited(_loadVideo(vid));
  }

  Future<void> _pickTag(String query) async {
    setState(() {
      _loading = true;
      _statusMsg = 'Đang tìm "$query" trên YouTube...';
    });
    await widget.controller.search(query);
    if (!mounted) return;
    for (final t in widget.controller.searchResults) {
      final vid =
          YoutubeVideoResolver.extractVideoId(t.id) ??
          YoutubeVideoResolver.extractVideoId(t.pathOrUrl) ??
          YoutubeVideoResolver.extractVideoId(t.coverArt ?? '');
      if (vid != null) {
        _urlCtrl.text = 'https://www.youtube.com/watch?v=$vid';
        await _loadVideo(vid);
        return;
      }
    }
    setState(() {
      _loading = false;
      _statusMsg = 'Không tìm thấy video YouTube cho "$query".';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final trackVid = _currentTrackVideoId();
    final showWebview =
        _supportsWebview &&
        _webviewReady &&
        _videoId != null &&
        _webview != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 92),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.dialogSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.borderStrong),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: p.danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.tv_rounded, size: 16, color: p.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      'Watch Party',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    if (trackVid != null)
                      TextButton.icon(
                        onPressed: () {
                          _urlCtrl.text =
                              'https://www.youtube.com/watch?v=$trackVid';
                          unawaited(_loadVideo(trackVid));
                        },
                        icon: Icon(
                          Icons.music_note_rounded,
                          size: 14,
                          color: p.accent,
                        ),
                        label: Text(
                          'Bài đang phát',
                          style: TextStyle(fontSize: 11.5, color: p.accent),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Đóng Watch Party',
                      onPressed: widget.onClose,
                      iconSize: 16,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(Icons.close_rounded, color: p.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _urlCtrl,
                        onSubmitted: (_) => _submitUrl(),
                        style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText:
                              'Dán link YouTube hoặc Video ID (11 ký tự)...',
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: p.textMuted,
                          ),
                          filled: true,
                          fillColor: p.surfaceElevated,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.border),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _submitUrl,
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                      ),
                      child: const Text(
                        'Phát',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.borderStrong),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (showWebview)
                          Webview(_webview!)
                        else
                          Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.ondemand_video_rounded,
                                  size: 40,
                                  color: p.textMuted,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _videoId != null
                                      ? 'Sẵn sàng phát YouTube ($_videoId)'
                                      : 'Dán link YouTube hoặc chọn chủ đề bên dưới để xem cùng nhau',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_loading)
                          Container(
                            color: Colors.black.withValues(alpha: 0.45),
                            alignment: Alignment.center,
                            child: CircularProgressIndicator(color: p.accent),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_statusMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _statusMsg!,
                    style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final tag in const [
                      'Lofi Chill',
                      'MV Vpop',
                      'EDM Remix',
                      'Anime OST',
                      'Podcast',
                    ])
                      OutlinedButton(
                        onPressed: () => unawaited(_pickTag(tag)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textSecondary,
                          side: BorderSide(color: p.border),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: Text(tag, style: const TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
