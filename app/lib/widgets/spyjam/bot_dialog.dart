import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';
import 'package:spytify_ferrum/widgets/spyjam/profile_card.dart';

Future<void> showBotCustomizerDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _BotDialog(controller: controller),
);

class _BotDialog extends StatefulWidget {
  const _BotDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_BotDialog> createState() => _BotDialogState();
}

class _BotDialogState extends State<_BotDialog> {
  FerrumController get _c => widget.controller;

  late final _name = TextEditingController(text: _c.customBotName);
  late String _prefix = _c.customBotPrefix;
  late String? _avatar = _c.customBotAvatarUrl;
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

  void _save() {
    _c.updateCustomBotConfig(
      name: _name.text,
      prefix: _prefix,
      avatarUrl: _avatar,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = _c.palette;
    final name = _name.text.trim();
    return SpyDialog(
      palette: p,
      title: tr('Bot nhạc', 'Music bot'),
      subtitle: tr(
        'Tên, ảnh và ký tự gọi bot trên máy này.',
        "The bot's name, picture and command key on this device.",
      ),
      dismissible: !_uploading,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SpyProfileAvatar(
                palette: p,
                name: name.isEmpty ? 'R' : name,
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
            hint: 'Rhythm',
            maxLength: 32,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          SpyFieldLabel(palette: p, label: tr('Ký tự gọi bot', 'Command key')),
          Row(
            children: [
              for (final prefix in const ['/', '!', '.'])
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: SpyChoicePill(
                    palette: p,
                    label: prefix,
                    selected: _prefix == prefix,
                    onTap: () => setState(() => _prefix = prefix),
                  ),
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
        SpyPillButton(
          palette: p,
          label: tr('Lưu bot', 'Save bot'),
          primary: true,
          onTap: _uploading ? null : _save,
        ),
      ],
    );
  }
}
