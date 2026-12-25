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
      title: 'Thêm vào máy chủ',
      width: 520,
      dismissible: !_saving,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyOptionPair(
            left: SpyOptionCard(
              palette: p,
              icon: Icons.chat_bubble_outline_rounded,
              title: 'Kênh chat',
              subtitle: 'Nhắn tin, gửi ảnh và chia sẻ bài hát.',
              selected: !_voice,
              onTap: () => setState(() => _voice = false),
            ),
            right: SpyOptionCard(
              palette: p,
              icon: Icons.headphones_rounded,
              title: 'Phòng nghe',
              subtitle: 'Nói chuyện và nghe nhạc cùng nhau.',
              selected: _voice,
              onTap: () => setState(() => _voice = true),
            ),
          ),
          const SizedBox(height: 20),
          SpyField(
            palette: p,
            controller: _name,
            label: _voice ? 'Tên phòng' : 'Tên kênh',
            hint: _voice ? 'vd: Phòng đêm khuya' : 'vd: nhạc-chill',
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
              title: 'Phát radio cả ngày',
              subtitle: 'Vào phòng là có nhạc, không cần ai mở bài.',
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
          label: _voice ? 'Tạo phòng' : 'Tạo kênh',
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
            title: preset.id == 'custom' ? 'Trạm của bạn' : preset.name,
            subtitle: preset.subtitle,
            selected: _station == preset.id,
            onTap: () => setState(() => _station = preset.id),
          ),
        ),
      if (_custom) ...[
        const SizedBox(height: 8),
        SpyField(
          palette: p,
          controller: _url,
          label: 'Link YouTube hoặc luồng phát',
          hint: 'https://',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        SpyField(palette: p, controller: _title, label: 'Tên trạm'),
        const SizedBox(height: 16),
        SpyField(
          palette: p,
          controller: _backups,
          label: 'Link dự phòng, mỗi dòng một link',
          maxLines: 3,
        ),
      ],
    ],
  );
}
