import 'dart:io';

import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_invite_panel.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';
import 'package:spytify_ferrum/widgets/spyjam/server_icon.dart';
import 'package:spytify_ferrum/widgets/spyjam_dialogs.dart'
    show showBotCustomizerDialog;

Future<void> showSpyJamServerSettingsDialog(
  BuildContext context,
  FerrumController controller, {
  required String serverId,
}) async {
  final server = controller.spyServers
      .where((s) => s.id == serverId)
      .firstOrNull;
  if (server == null) return;
  await showDialog<void>(
    context: context,
    builder: (_) =>
        _ServerSettingsDialog(controller: controller, server: server),
  );
}

const _memberLimits = [
  (0, 'Không giới hạn'),
  (10, '10'),
  (25, '25'),
  (50, '50'),
  (100, '100'),
];

/// Tên tag không kèm biểu tượng cảm xúc ở đầu.
String _tagLabel(SpyJamTag tag) =>
    tag.name.replaceFirst(RegExp(r'^[^\p{L}\p{N}]+', unicode: true), '');

class _ServerSettingsDialog extends StatefulWidget {
  const _ServerSettingsDialog({required this.controller, required this.server});

  final FerrumController controller;
  final SpyJamServerDto server;

  @override
  State<_ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<_ServerSettingsDialog> {
  late final FerrumController _c = widget.controller;
  late final String _id = widget.server.id;
  late final SpyJamServerSettings _saved = _c.spyJamServerSettings(_id);
  late final _name = TextEditingController(text: _saved.name);
  late final _description = TextEditingController(text: _saved.description);
  final _newTag = TextEditingController();
  late int _limit = _saved.memberLimit;
  late bool _allowInvites = _saved.allowInvites;
  late bool _public = _saved.isPublic;
  late final Set<String> _tags = _c.mySelectedTagIdsForServer(_id).toSet();
  String? _iconPath;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _newTag.dispose();
    super.dispose();
  }

  Future<void> _run(Future<bool> Function() action, String failure) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await action();
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = failure;
    });
  }

  Future<void> _save() => _run(() async {
    final before = _c.mySelectedTagIdsForServer(_id).toSet();
    if (before.length != _tags.length || !before.containsAll(_tags)) {
      if (!await _c.saveMemberTagsToCloud(_id, _tags.toList()) &&
          _c.rustReady) {
        return false;
      }
    }
    if (!_c.canManageServer(_id)) return true;
    return _c.updateSpyJamServerSettings(
      serverId: _id,
      name: _name.text,
      description: _description.text,
      memberLimit: _limit,
      allowInvites: _allowInvites,
      isPublic: _public,
      iconPath: _iconPath,
    );
  }, 'Chưa lưu được. Kiểm tra mạng rồi thử lại.');

  Future<void> _delete() async {
    final sure = await showSpyConfirm(
      context,
      palette: _c.palette,
      title: 'Xóa ${widget.server.name}?',
      message: 'Mọi kênh và tin nhắn sẽ mất hẳn, không khôi phục được.',
      confirmLabel: 'Xóa máy chủ',
    );
    if (!sure) return;
    await _run(
      () => _c.deleteSpyJamServer(_id),
      'Chưa xóa được máy chủ. Kiểm tra mạng rồi thử lại.',
    );
  }

  Future<void> _addTag() async {
    final name = _newTag.text.trim();
    if (name.isEmpty) return;
    final tag = await _c.addServerTag(_id, name);
    if (!mounted) return;
    setState(() {
      if (tag == null) {
        _error = 'Chưa thêm được tag. Kiểm tra mạng rồi thử lại.';
      } else {
        _tags.add(tag.id);
        _newTag.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final p = _c.palette;
      final manager = _c.canManageServer(_id);
      return SpyDialog(
        palette: p,
        title: 'Cài đặt máy chủ',
        width: 640,
        dismissible: !_busy,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (manager) ..._buildOverview(p),
            _heading(p, 'Mời bạn bè'),
            SpyInvitePanel(
              palette: p,
              link: _c.buildRealInviteLink(serverId: _id, isVoice: false),
              people: _c.invitableFriends(_id),
              emptyText: 'Không còn người bạn nào để mời. Sao chép link ở trên để gửi cho người khác.',
              onInvite: (m) => _c.sendServerInviteToFriend(m, widget.server),
            ),
            ..._buildTags(p, manager),
            ..._buildMembers(p, manager),
            if (_c.isServerOwner(_id)) ...[
              _heading(p, 'Xóa máy chủ'),
              Text(
                'Mọi kênh và tin nhắn sẽ mất hẳn.',
                style: TextStyle(fontSize: 15, color: p.textSecondary),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: SpyPillButton(
                  palette: p,
                  label: 'Xóa máy chủ',
                  danger: true,
                  onTap: _busy ? null : _delete,
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (_error != null)
            SizedBox(
              width: double.infinity,
              child: SpyDialogError(palette: p, message: _error!),
            ),
          SpyPillButton(
            palette: p,
            label: 'Lưu thay đổi',
            primary: true,
            busy: _busy,
            onTap: _name.text.trim().isEmpty ? null : _save,
          ),
        ],
      );
    },
  );

  Widget _heading(SpyPalette p, String text) => Padding(
    padding: const EdgeInsets.only(top: 32, bottom: 12),
    child: Text(text, style: spyDisplayStyle(p, size: 20)),
  );

  List<Widget> _buildOverview(SpyPalette p) => [
    Row(
      children: [
        SpyServerIcon(
          palette: p,
          name: _name.text,
          icon: _saved.icon,
          image: _iconPath == null ? null : FileImage(File(_iconPath!)),
          size: 84,
        ),
        const SizedBox(width: 16),
        SpyPillButton(
          palette: p,
          label: 'Đổi ảnh',
          height: 44,
          onTap: _busy
              ? null
              : () async {
                  final path = await Win32Bridge.pickImageFile();
                  if (path != null && mounted) {
                    setState(() => _iconPath = path);
                  }
                },
        ),
      ],
    ),
    const SizedBox(height: 20),
    SpyField(
      palette: p,
      controller: _name,
      label: 'Tên máy chủ',
      maxLength: 60,
      onChanged: (_) => setState(() {}),
    ),
    const SizedBox(height: 16),
    SpyField(
      palette: p,
      controller: _description,
      label: 'Mô tả ngắn',
      maxLength: 160,
    ),
    const SizedBox(height: 16),
    SpyFieldLabel(palette: p, label: 'Số thành viên tối đa'),
    Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final (value, label) in _memberLimits)
          SpyChoicePill(
            palette: p,
            label: label,
            selected: _limit == value,
            onTap: () => setState(() => _limit = value),
          ),
      ],
    ),
    const SizedBox(height: 12),
    SpySwitchRow(
      palette: p,
      title: 'Hiện trong Cộng đồng',
      subtitle: 'Ai cũng thấy và xin vào được. Bạn hoặc Mod duyệt từng người, kể cả người có link.',
      value: _public,
      onChanged: (value) => setState(() => _public = value),
    ),
    SpySwitchRow(
      palette: p,
      title: 'Thành viên được mời người khác',
      value: _allowInvites,
      onChanged: (value) => setState(() => _allowInvites = value),
    ),
  ];

  List<Widget> _buildTags(SpyPalette p, bool manager) => [
    _heading(p, 'Sở thích của bạn'),
    Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final tag in _c.serverTagsFor(_id))
          SpyChoicePill(
            palette: p,
            label: _tagLabel(tag),
            selected: _tags.contains(tag.id),
            onTap: () => setState(() {
              if (!_tags.remove(tag.id)) _tags.add(tag.id);
            }),
          ),
      ],
    ),
    if (manager) ...[
      const SizedBox(height: 12),
      SpyField(
        palette: p,
        controller: _newTag,
        hint: 'Thêm sở thích mới cho máy chủ',
        maxLength: 40,
        onSubmitted: (_) => _addTag(),
        suffix: IconButton(
          tooltip: 'Thêm sở thích',
          onPressed: _addTag,
          icon: const Icon(Icons.add_rounded),
        ),
      ),
    ],
  ];

  List<Widget> _buildMembers(SpyPalette p, bool manager) {
    final members = _c.activeServerId == _id
        ? _c.spyMembers
        : const <SpyJamMember>[];
    return [
      _heading(p, 'Thành viên'),
      if (members.isEmpty)
        Text(
          'Chưa có ai ngoài bạn.',
          style: TextStyle(fontSize: 15, color: p.textSecondary),
        ),
      for (final m in members)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              ClipOval(
                child: SpyServerIcon(
                  palette: p,
                  name: m.displayName,
                  icon: m.avatarUrl ?? '',
                  size: 40,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  m.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ),
              Text(
                m.roleLabel ?? '@${m.username}',
                style: TextStyle(fontSize: 14, color: p.textSecondary),
              ),
            ],
          ),
        ),
      if (manager) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: SpyPillButton(
            palette: p,
            label: 'Chỉnh bot nhạc',
            onTap: () => showBotCustomizerDialog(context, _c, p),
          ),
        ),
      ],
    ];
  }
}
