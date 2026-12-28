import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';
import 'package:spytify_ferrum/widgets/spyjam/profile_card.dart';

/// Chỉnh [bot], hoặc thêm bot mới cho máy chủ khi [bot] trống.
Future<void> showBotCustomizerDialog(
  BuildContext context,
  FerrumController controller, {
  required String serverId,
  SpyMusicBot? bot,
}) => showDialog<void>(
  context: context,
  builder: (_) =>
      _BotDialog(controller: controller, serverId: serverId, bot: bot),
);

class _BotDialog extends StatefulWidget {
  const _BotDialog({
    required this.controller,
    required this.serverId,
    this.bot,
  });

  final FerrumController controller;
  final String serverId;
  final SpyMusicBot? bot;

  @override
  State<_BotDialog> createState() => _BotDialogState();
}

class _BotDialogState extends State<_BotDialog> {
  FerrumController get _c => widget.controller;

  late final SpyMusicBot? _bot = widget.bot;
  late final bool _isBase = _bot?.isBase ?? false;

  /// Chỉ những ký tự chưa bot nào khác trong máy chủ dùng.
  List<String> get _prefixes {
    final free = _c.freeBotPrefixes(widget.serverId, botId: _bot?.id);
    return _isBase ? ['/', ...free] : free;
  }

  late final _name = TextEditingController(text: _bot?.name ?? '');
  late String _prefix = _prefixes.contains(_bot?.prefix)
      ? _bot!.prefix
      : _prefixes.first;
  late String? _avatar = _bot?.avatarUrl;
  bool _saving = false;
  bool _uploading = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<String?> _localImageFallback(String path) async {
    if (_isBase) return path;
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > 350 * 1024) return null;
      final lower = path.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
          ? 'image/webp'
          : lower.endsWith('.gif')
          ? 'image/gif'
          : 'image/jpeg';
      return 'data:$mime;base64,${base64Encode(bytes)}';
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickPicture() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || path.isEmpty || !mounted) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    final url = await _c.uploadImageToR2(
      folder: 'bots',
      scope: widget.serverId.isNotEmpty ? widget.serverId : 'bot_custom',
      filePath: path,
    );
    final resolved = url ?? await _localImageFallback(path);
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (resolved == null) {
        _error = _c.uploadError.isNotEmpty
            ? _c.uploadError
            : tr(
                'Không tải được ảnh lên máy chủ. Hãy chọn ảnh nhỏ hơn 350KB hoặc thử lại.',
                'Could not upload picture. Try an image under 350KB or retry.',
              );
      } else {
        _avatar = resolved;
      }
    });
  }

  Future<void> _save() async {
    if (_isBase) {
      _c.updateCustomBotConfig(
        name: _name.text,
        prefix: _prefix,
        avatarUrl: _avatar,
      );
      Navigator.of(context).pop();
      return;
    }
    await _run(
      () => _c.saveServerMusicBot(
        widget.serverId,
        botId: _bot?.id,
        name: _name.text,
        prefix: _prefix,
        avatarUrl: _avatar,
      ),
    );
  }

  Future<void> _delete() async {
    final bot = _bot!;
    final sure = await showSpyConfirm(
      context,
      palette: _c.palette,
      title: tr('Xóa bot ${bot.name}?', 'Delete ${bot.name}?'),
      message: tr(
        'Bot sẽ biến mất với mọi thành viên của máy chủ.',
        'The bot will be gone for everyone in the server.',
      ),
      confirmLabel: tr('Xóa bot', 'Delete bot'),
    );
    if (!sure || !mounted) return;
    await _run(() => _c.deleteServerMusicBot(widget.serverId, bot.id));
  }

  Future<void> _run(Future<String?> Function() change) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await change();
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
      // Người khác có thể vừa lấy ký tự đang chọn.
      if (!_prefixes.contains(_prefix)) _prefix = _prefixes.first;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _c.palette;
    final name = _name.text.trim();
    return SpyDialog(
      palette: p,
      title: _bot == null
          ? tr('Thêm bot nhạc', 'Add music bot')
          : tr('Bot nhạc', 'Music bot'),
      subtitle: _isBase
          ? tr(
              'Tên, ảnh và ký tự gọi bot trên máy này.',
              "The bot's name, picture and command key on this device.",
            )
          : tr(
              'Mọi thành viên của máy chủ đều thấy và gọi được bot này.',
              'Everyone in the server can see and call this bot.',
            ),
      dismissible: !_uploading && !_saving,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SpyProfileAvatar(
                palette: p,
                name: name.isEmpty ? 'B' : name,
                image: _avatar,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SpyPillButton(
                    palette: p,
                    label: _avatar == null
                        ? tr('Chọn ảnh', 'Choose picture')
                        : tr('Đổi ảnh', 'Change picture'),
                    height: 44,
                    busy: _uploading,
                    onTap: _uploading ? null : _pickPicture,
                  ),
                ),
              ),
            ],
          ),
          if (_error != null) SpyDialogError(palette: p, message: _error!),
          const SizedBox(height: 20),
          SpyField(
            palette: p,
            controller: _name,
            label: tr('Tên bot', 'Bot name'),
            hint: _isBase ? 'Rhythm' : 'Night DJ',
            maxLength: 32,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          SpyFieldLabel(palette: p, label: tr('Ký tự gọi bot', 'Command key')),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final prefix in _prefixes)
                SpyChoicePill(
                  palette: p,
                  label: prefix,
                  selected: _prefix == prefix,
                  onTap: () => setState(() => _prefix = prefix),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tr(
              'Gõ ${_prefix}p và tên bài trong kênh chat để bot phát nhạc. Mỗi bot dùng một ký tự riêng.',
              'Type ${_prefix}p and a song name in a chat channel to play music. Each bot has its own key.',
            ),
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
      actions: [
        if (_bot != null && !_isBase)
          SpyPillButton(
            palette: p,
            label: tr('Xóa bot', 'Delete bot'),
            danger: true,
            onTap: _uploading || _saving ? null : _delete,
          ),
        SpyPillButton(
          palette: p,
          label: _bot == null
              ? tr('Thêm bot', 'Add bot')
              : tr('Lưu bot', 'Save bot'),
          primary: true,
          busy: _saving,
          onTap: _uploading || _saving ? null : _save,
        ),
      ],
    );
  }
}
