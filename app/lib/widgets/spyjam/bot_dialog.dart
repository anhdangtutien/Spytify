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
  late final List<String> _prefixes = _isBase
      ? [
          '/',
          for (final item in _c.freeBotPrefixes(widget.serverId))
            if (item == '!' || item == '.') item,
        ]
      : _c.freeBotPrefixes(widget.serverId, botId: _bot?.id);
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

  Future<void> _pickPicture() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || path.isEmpty || !mounted) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    final url = await _c.uploadImageToR2(
      folder: 'avatars',
      scope: 'bot_custom',
      filePath: path,
    );
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (url == null) {
        _error = tr(
          'Chưa tải được ảnh lên. Kiểm tra mạng rồi thử lại.',
          "Couldn't upload the picture. Check your connection and try again.",
        );
      } else {
        _avatar = url;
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

  Future<void> _run(Future<bool> Function() change) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final ok = await change();
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _error = tr(
        'Chưa lưu được. Kiểm tra mạng và quyền quản lý máy chủ rồi thử lại.',
        "Couldn't save. Check your connection and that you can manage this server.",
      );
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
              'Gõ ${_prefix}p và tên bài trong kênh chat để bot phát nhạc.',
              'Type ${_prefix}p and a song name in a chat channel to play music.',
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
