import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';
import 'package:spytify_ferrum/widgets/spyjam/server_icon.dart';

Future<void> showCreateSpyJamServerDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _CreateServerDialog(controller: controller),
);

typedef _Channel = ({String name, String kind});

/// Bộ kênh có sẵn khi tạo máy chủ.
List<({String label, List<_Channel> channels})> get _starters => [
  (
    label: tr('Bạn bè', 'Friends'),
    channels: [
      (name: tr('trò-chuyện-chung', 'general-chat'), kind: 'text'),
      (name: tr('Phòng nghe chung', 'Shared listening room'), kind: 'voice'),
    ],
  ),
  (
    label: tr('Cộng đồng nhạc', 'Music community'),
    channels: [
      (name: tr('giới-thiệu', 'introductions'), kind: 'text'),
      (name: tr('chia-sẻ-nhạc', 'share-music'), kind: 'text'),
      (name: tr('trò-chuyện-chung', 'general-chat'), kind: 'text'),
      (name: tr('Phòng nghe chung', 'Shared listening room'), kind: 'voice'),
      (name: tr('Phòng nghe đêm', 'Late night room'), kind: 'voice'),
    ],
  ),
  (
    label: tr('Học và làm việc', 'Study and work'),
    channels: [
      (name: tr('trò-chuyện-chung', 'general-chat'), kind: 'text'),
      (name: tr('tài-liệu', 'resources'), kind: 'text'),
      (name: tr('Phòng tập trung', 'Focus room'), kind: 'voice'),
      (name: tr('Phòng nghỉ', 'Break room'), kind: 'voice'),
    ],
  ),
];

class _CreateServerDialog extends StatefulWidget {
  const _CreateServerDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_CreateServerDialog> createState() => _CreateServerDialogState();
}

class _CreateServerDialogState extends State<_CreateServerDialog> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _link = TextEditingController();
  bool _joining = false;
  bool _public = true;
  int _starter = 0;
  String? _iconPath;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _link.dispose();
    super.dispose();
  }

  bool get _ready =>
      (_joining ? _link : _name).text.trim().isNotEmpty && !_busy;

  Future<void> _pickIcon() async {
    final path = await Win32Bridge.pickImageFile();
    if (path != null && mounted) setState(() => _iconPath = path);
  }

  Future<void> _submit() async {
    if (!_ready) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final c = widget.controller;
    String? error;
    if (_joining) {
      error = await c.joinByInviteLink(_link.text.trim());
    } else {
      final ok = await c.createSpyJamServer(
        name: _name.text,
        description: _description.text,
        iconPath: _iconPath,
        isPublic: _public,
        channels: _starters[_starter].channels,
      );
      if (!ok) {
        error =
            c.statusNotice ??
            tr('Chưa tạo được máy chủ.', "Couldn't create the server.");
      }
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    return SpyDialog(
      palette: p,
      title: _joining
          ? tr('Vào bằng link mời', 'Join with an invite link')
          : tr('Tạo máy chủ', 'Create server'),
      width: 520,
      dismissible: !_busy,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.surfaceElevated,
                borderRadius: BorderRadius.circular(26),
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (joining, label) in [
                      (false, tr('Tạo mới', 'Create new')),
                      (true, tr('Có link mời', 'I have a link')),
                    ])
                      SpyChoicePill(
                        palette: p,
                        label: label,
                        selected: _joining == joining,
                        onTap: () => setState(() {
                          _joining = joining;
                          _error = null;
                        }),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (_joining)
            SpyField(
              key: const ValueKey('invite-link'),
              palette: p,
              controller: _link,
              label: tr('Link mời', 'Invite link'),
              hint: 'https://spytify.stream/?join=',
              autofocus: true,
              enabled: !_busy,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            )
          else
            ..._buildCreate(p),
          if (_error != null) SpyDialogError(palette: p, message: _error!),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: _joining
              ? tr('Vào máy chủ', 'Join server')
              : tr('Tạo máy chủ', 'Create server'),
          primary: true,
          busy: _busy,
          onTap: _ready ? _submit : null,
        ),
      ],
    );
  }

  List<Widget> _buildCreate(SpyPalette p) {
    final channels = _starters[_starter].channels;
    return [
      Row(
        children: [
          SpyServerIcon(
            palette: p,
            name: _name.text,
            image: _iconPath == null ? null : FileImage(File(_iconPath!)),
            official: _name.text.trim().isEmpty && _iconPath == null,
            size: 84,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _name.text.trim().isEmpty
                      ? tr('Máy chủ của bạn', 'Your server')
                      : _name.text.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: spyDisplayStyle(p, size: 22),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SpyPillButton(
                      palette: p,
                      label: _iconPath == null
                          ? tr('Chọn ảnh', 'Choose picture')
                          : tr('Đổi ảnh', 'Change picture'),
                      height: 44,
                      onTap: _busy ? null : _pickIcon,
                    ),
                    if (_iconPath != null)
                      SpyPillButton(
                        palette: p,
                        label: tr('Bỏ ảnh', 'Remove picture'),
                        height: 44,
                        onTap: _busy
                            ? null
                            : () => setState(() => _iconPath = null),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 20),
      SpyField(
        key: const ValueKey('server-name'),
        palette: p,
        controller: _name,
        label: tr('Tên máy chủ', 'Server name'),
        hint: tr('vd: Hội nghe nhạc đêm', 'e.g. Night listeners'),
        autofocus: true,
        maxLength: 60,
        enabled: !_busy,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      const SizedBox(height: 16),
      SpyField(
        palette: p,
        controller: _description,
        label: tr(
          'Mô tả ngắn (không bắt buộc)',
          'Short description (optional)',
        ),
        maxLength: 160,
        enabled: !_busy,
      ),
      const SizedBox(height: 16),
      SpyFieldLabel(palette: p, label: tr('Kênh có sẵn', 'Starting channels')),
      Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final (index, starter) in _starters.indexed)
            SpyChoicePill(
              palette: p,
              label: starter.label,
              selected: _starter == index,
              onTap: () => setState(() => _starter = index),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        [for (final channel in channels) channel.name].join(', '),
        style: TextStyle(fontSize: 14, height: 1.45, color: p.textSecondary),
      ),
      const SizedBox(height: 12),
      SpySwitchRow(
        palette: p,
        title: tr('Hiện trong Cộng đồng', 'Show in Community'),
        subtitle: tr(
          'Ai cũng thấy và xin vào được. Bạn hoặc Mod duyệt từng người.',
          'Anyone can see it and ask to join. You or a Mod approve each person.',
        ),
        value: _public,
        onChanged: _busy ? null : (value) => setState(() => _public = value),
      ),
    ];
  }
}
