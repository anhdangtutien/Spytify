import 'dart:async';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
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
import 'package:spytify_ferrum/widgets/spyjam/bot_dialog.dart';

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

List<(int, String)> get _memberLimits => [
  (0, tr('Không giới hạn', 'No limit')),
  (10, '10'),
  (25, '25'),
  (50, '50'),
  (100, '100'),
];

List<(int, String)> get _autoDeleteOptions => [
  (0, tr('Tắt', 'Off')),
  (6, tr('6 giờ', '6h')),
  (12, tr('12 giờ', '12h')),
  (24, tr('24 giờ', '24h')),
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
  late int _autoDeleteHours = _saved.autoDeleteHours;
  late bool _allowInvites = _saved.allowInvites;
  late bool _public = _saved.isPublic;
  late final Set<String> _tags = _c.mySelectedTagIdsForServer(_id).toSet();
  String? _iconPath;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_c.rustReady && _c.canManageServer(_id)) {
      unawaited(_c.loadJoinRequests());
    }
  }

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
    _c.uploadError = '';
    final ok = await action();
    if (!mounted) return;
    if (ok) {
      final nav = Navigator.of(context);
      if (nav.canPop()) nav.pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = _c.uploadError.isEmpty ? failure : _c.uploadError;
    });
  }

  Future<void> _save() => _run(
    () async {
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
        autoDeleteHours: _autoDeleteHours,
        iconPath: _iconPath,
      );
    },
    tr(
      'Chưa lưu được. Kiểm tra mạng rồi thử lại.',
      "Couldn't save. Check your connection and try again.",
    ),
  );

  Future<void> _delete() async {
    final sure = await showSpyConfirm(
      context,
      palette: _c.palette,
      title: tr('Xóa ${widget.server.name}?', 'Delete ${widget.server.name}?'),
      message: tr(
        'Mọi kênh và tin nhắn sẽ mất hẳn, không khôi phục được.',
        'All channels and messages will be gone for good.',
      ),
      confirmLabel: tr('Xóa máy chủ', 'Delete server'),
    );
    if (!sure) return;
    await _run(
      () => _c.deleteSpyJamServer(_id),
      tr(
        'Chưa xóa được máy chủ. Kiểm tra mạng rồi thử lại.',
        "Couldn't delete the server. Check your connection and try again.",
      ),
    );
  }

  Future<void> _addTag() async {
    final name = _newTag.text.trim();
    if (name.isEmpty) return;
    final tag = await _c.addServerTag(_id, name);
    if (!mounted) return;
    setState(() {
      if (tag == null) {
        _error = tr(
          'Chưa thêm được tag. Kiểm tra mạng rồi thử lại.',
          "Couldn't add the tag. Check your connection and try again.",
        );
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
        title: tr('Cài đặt máy chủ', 'Server settings'),
        width: 640,
        dismissible: !_busy,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (manager) ..._buildOverview(p),
            _heading(p, tr('Mời bạn bè', 'Invite friends')),
            SpyInvitePanel(
              palette: p,
              link: _c.buildRealInviteLink(serverId: _id, isVoice: false),
              people: _c.invitableFriends(_id),
              emptyText: tr(
                'Không còn người bạn nào để mời. Sao chép link ở trên để gửi cho người khác.',
                'No more friends to invite. Copy the link above to send it to others.',
              ),
              onInvite: (m) => _c.sendServerInviteToFriend(m, widget.server),
            ),
            ..._buildTags(p, manager),
            ..._buildMembers(p, manager),
            if (_c.isServerOwner(_id)) ...[
              _heading(p, tr('Xóa máy chủ', 'Delete server')),
              Text(
                tr(
                  'Mọi kênh và tin nhắn sẽ mất hẳn.',
                  'All channels and messages will be gone for good.',
                ),
                style: TextStyle(fontSize: 15, color: p.textSecondary),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: SpyPillButton(
                  palette: p,
                  label: tr('Xóa máy chủ', 'Delete server'),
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
            label: tr('Lưu thay đổi', 'Save changes'),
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
          label: tr('Đổi ảnh', 'Change picture'),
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
      label: tr('Tên máy chủ', 'Server name'),
      maxLength: 60,
      onChanged: (_) => setState(() {}),
    ),
    const SizedBox(height: 16),
    SpyField(
      palette: p,
      controller: _description,
      label: tr('Mô tả ngắn', 'Short description'),
      maxLength: 160,
    ),
    const SizedBox(height: 16),
    SpyFieldLabel(
      palette: p,
      label: tr('Số thành viên tối đa', 'Member limit'),
    ),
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
    const SizedBox(height: 16),
    SpyFieldLabel(
      palette: p,
      label: tr('Tự xóa tin nhắn', 'Auto-delete messages'),
    ),
    Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final (value, label) in _autoDeleteOptions)
          SpyChoicePill(
            palette: p,
            label: label,
            selected: _autoDeleteHours == value,
            onTap: () => setState(() => _autoDeleteHours = value),
          ),
      ],
    ),
    const SizedBox(height: 12),
    SpySwitchRow(
      palette: p,
      title: tr('Hiện trong Cộng đồng', 'Show in Community'),
      subtitle: tr(
        'Ai cũng thấy và xin vào được. Bạn hoặc Mod duyệt từng người, kể cả người có link.',
        'Anyone can see it and ask to join. You or a Mod approve each person, even with a link.',
      ),
      value: _public,
      onChanged: (value) => setState(() => _public = value),
    ),
    SpySwitchRow(
      palette: p,
      title: tr('Thành viên được mời người khác', 'Members can invite others'),
      value: _allowInvites,
      onChanged: (value) => setState(() => _allowInvites = value),
    ),
  ];

  List<Widget> _buildTags(SpyPalette p, bool manager) => [
    _heading(p, tr('Sở thích của bạn', 'Your interests')),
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
        hint: tr(
          'Thêm sở thích mới cho máy chủ',
          'Add a new interest to the server',
        ),
        maxLength: 40,
        onSubmitted: (_) => _addTag(),
        suffix: IconButton(
          tooltip: tr('Thêm sở thích', 'Add interest'),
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
    final pendingRequests = manager
        ? _c.joinRequestsForServer(_id)
        : const <SpyJoinRequest>[];
    return [
      if (manager && pendingRequests.isNotEmpty) ...[
        _heading(
          p,
          tr(
            'Yêu cầu xin vào (${pendingRequests.length})',
            'Join requests (${pendingRequests.length})',
          ),
        ),
        for (final req in pendingRequests)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        req.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        tr('Muốn tham gia máy chủ này', 'Wants to join this server'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SpyPillButton(
                  palette: p,
                  label: tr('Duyệt', 'Approve'),
                  primary: true,
                  height: 36,
                  onTap: _busy
                      ? null
                      : () async {
                          await _c.answerJoinRequest(req, accept: true);
                          if (mounted) setState(() {});
                        },
                ),
                const SizedBox(width: 6),
                SpyPillButton(
                  palette: p,
                  label: tr('Từ chối', 'Decline'),
                  height: 36,
                  onTap: _busy
                      ? null
                      : () async {
                          await _c.answerJoinRequest(req, accept: false);
                          if (mounted) setState(() {});
                        },
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
      ],
      _heading(p, tr('Thành viên', 'Member')),
      if (members.isEmpty)
        Text(
          tr('Chưa có ai ngoài bạn.', 'No one here but you.'),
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
                m.roleLabel == null ? '@${m.username}' : trRole(m.roleLabel!),
                style: TextStyle(fontSize: 14, color: p.textSecondary),
              ),
            ],
          ),
        ),
      if (manager)
        ListenableBuilder(
          listenable: _c,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _buildBots(p),
          ),
        ),
    ];
  }

  List<Widget> _buildBots(SpyPalette p) {
    final bots = _c.musicBotsOf(_id);
    const most = SpyMusicBot.maxPerServer;
    return [
      _heading(
        p,
        tr(
          'Bot nhạc (${bots.length}/$most)',
          'Music bots (${bots.length}/$most)',
        ),
      ),
      for (final bot in bots)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              ClipOval(
                child: SpyServerIcon(
                  palette: p,
                  name: bot.name,
                  icon: bot.avatarUrl ?? '',
                  size: 40,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bot.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      tr(
                        'Gõ ${bot.prefix}p và tên bài để gọi',
                        'Type ${bot.prefix}p and a song name',
                      ),
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SpyPillButton(
                palette: p,
                label: tr('Chỉnh', 'Edit'),
                height: 44,
                onTap: () => showBotCustomizerDialog(
                  context,
                  _c,
                  serverId: _id,
                  bot: bot,
                ),
              ),
            ],
          ),
        ),
      if (bots.length < most) ...[
        const SizedBox(height: 8),
        SpyPillButton(
          palette: p,
          label: tr('Thêm bot nhạc', 'Add music bot'),
          icon: Icons.add_rounded,
          onTap: () => showBotCustomizerDialog(context, _c, serverId: _id),
        ),
      ],
    ];
  }
}
