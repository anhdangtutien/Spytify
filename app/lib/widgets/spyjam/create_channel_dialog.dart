import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';

/// Thêm kênh chat hoặc phòng nghe. [voice] chọn sẵn bên phòng nghe.
Future<void> showCreateChannelDialog(
  BuildContext context,
  FerrumController controller, {
  required bool voice,
}) => showDialog<void>(
  context: context,
  builder: (_) => _CreateChannelDialog(controller: controller, voice: voice),
);

class _CreateChannelDialog extends StatefulWidget {
  const _CreateChannelDialog({required this.controller, required this.voice});

  final FerrumController controller;
  final bool voice;

  @override
  State<_CreateChannelDialog> createState() => _CreateChannelDialogState();
}

class _CreateChannelDialogState extends State<_CreateChannelDialog> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _title = TextEditingController();
  final _backups = TextEditingController();
  late bool _voice = widget.voice;
  bool _radio = false;
  String _station = kSpyJamRadioPresets.first.id;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final field in [_name, _url, _title, _backups]) {
      field.dispose();
    }
    super.dispose();
  }

  bool get _custom => _voice && _radio && _station == 'custom';

  bool get _ready =>
      _name.text.trim().isNotEmpty && (!_custom || _url.text.trim().isNotEmpty);

  Future<void> _submit() async {
    if (!_ready || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final radio = _voice && _radio;
    final ok = await widget.controller.createSpyJamChannel(
      name: _name.text,
      kind: _voice ? 'voice' : 'text',
      isRadio: radio,
      djBotId: radio ? _station : null,
      customStreamUrl: _custom ? _url.text.trim() : null,
      customStreamTitle: _custom ? _title.text.trim() : null,
      customBackupStreams: [
        if (_custom)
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
      _error = widget.controller.statusNotice;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    return SpyDialog(
      palette: p,
      title: tr('Thêm vào máy chủ', 'Add to server'),
      width: 520,
      dismissible: !_saving,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyOptionPair(
            left: SpyOptionCard(
              palette: p,
              icon: Icons.chat_bubble_outline_rounded,
              title: tr('Kênh chat', 'Chat channel'),
              subtitle: tr(
                'Nhắn tin, gửi ảnh và chia sẻ bài hát.',
                'Send messages, images and songs.',
              ),
              selected: !_voice,
              onTap: () => setState(() => _voice = false),
            ),
            right: SpyOptionCard(
              palette: p,
              icon: Icons.headphones_rounded,
              title: tr('Phòng nghe', 'Listening rooms'),
              subtitle: tr(
                'Nói chuyện và nghe nhạc cùng nhau.',
                'Talk and listen to music together.',
              ),
              selected: _voice,
              onTap: () => setState(() => _voice = true),
            ),
          ),
          const SizedBox(height: 20),
          SpyField(
            palette: p,
            controller: _name,
            label: _voice
                ? tr('Tên phòng', 'Room name')
                : tr('Tên kênh', 'Channel name'),
            hint: _voice
                ? tr('vd: Phòng đêm khuya', 'e.g. Late night room')
                : tr('vd: nhạc-chill', 'e.g. chill-music'),
            autofocus: true,
            maxLength: 80,
            enabled: !_saving,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          if (_voice) ...[
            const SizedBox(height: 12),
            SpySwitchRow(
              palette: p,
              title: tr('Phát radio cả ngày', 'Play radio all day'),
              subtitle: tr(
                'Vào phòng là có nhạc, không cần ai mở bài.',
                'Music plays as soon as someone joins.',
              ),
              value: _radio,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _radio = value),
            ),
            if (_radio) _buildStations(p),
          ],
          if (_error != null) SpyDialogError(palette: p, message: _error!),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: _voice
              ? tr('Tạo phòng', 'Create room')
              : tr('Tạo kênh', 'Create channel'),
          primary: true,
          busy: _saving,
          onTap: _ready ? _submit : null,
        ),
      ],
    );
  }

  Widget _buildStations(SpyPalette p) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 8),
      for (final preset in kSpyJamRadioPresets)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SpyOptionCard(
            palette: p,
            title: preset.id == 'custom'
                ? tr('Trạm của bạn', 'Your station')
                : preset.name,
            subtitle: preset.id == 'custom'
                ? tr(
                    'Tự nhập link YouTube / luồng 24/7',
                    'Enter a YouTube link or 24/7 stream',
                  )
                : preset.subtitle,
            selected: _station == preset.id,
            onTap: () => setState(() => _station = preset.id),
          ),
        ),
      if (_custom) ...[
        const SizedBox(height: 8),
        SpyField(
          palette: p,
          controller: _url,
          label: tr('Link YouTube hoặc luồng phát', 'YouTube link or stream'),
          hint: 'https://',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        SpyField(
          palette: p,
          controller: _title,
          label: tr('Tên trạm', 'Station name'),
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
        ),
      ],
    ],
  );
}
