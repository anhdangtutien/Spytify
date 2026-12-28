import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';

/// Đổi tên một phòng nghe.
Future<void> showRenameRoomDialog(
  BuildContext context,
  FerrumController controller,
  SpyJamChannelDto room,
) => showDialog<void>(
  context: context,
  builder: (_) => _RenameRoomDialog(controller: controller, room: room),
);

class _RenameRoomDialog extends StatefulWidget {
  const _RenameRoomDialog({required this.controller, required this.room});

  final FerrumController controller;
  final SpyJamChannelDto room;

  @override
  State<_RenameRoomDialog> createState() => _RenameRoomDialogState();
}

class _RenameRoomDialogState extends State<_RenameRoomDialog> {
  late final _name = TextEditingController(text: widget.room.name);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _ready {
    final name = _name.text.trim();
    return name.isNotEmpty && name != widget.room.name;
  }

  Future<void> _submit() async {
    if (!_ready || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.controller.renameVoiceRoom(
      widget.room,
      _name.text,
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final isText = widget.room.kind != 'voice';
    return SpyDialog(
      palette: p,
      title: isText
          ? tr('Đổi tên kênh', 'Rename channel')
          : tr('Đổi tên phòng', 'Rename room'),
      dismissible: !_saving,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyField(
            palette: p,
            controller: _name,
            label: isText
                ? tr('Tên kênh', 'Channel name')
                : tr('Tên phòng', 'Room name'),
            autofocus: true,
            maxLength: 80,
            enabled: !_saving,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) SpyDialogError(palette: p, message: _error!),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Lưu tên', 'Save name'),
          primary: true,
          busy: _saving,
          onTap: _ready ? _submit : null,
        ),
      ],
    );
  }
}
