import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/avatar_crop_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';
import 'package:spytify_ferrum/widgets/spyjam/profile_card.dart';

Future<void> showSpyJamProfileEditorDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _ProfileEditorDialog(controller: controller),
);

const _bannerColors = [
  '#18181B',
  '#273347',
  '#2F368A',
  '#5B21B6',
  '#831843',
  '#7F1D1D',
  '#14532D',
  '#172554',
];

class _ProfileEditorDialog extends StatefulWidget {
  const _ProfileEditorDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_ProfileEditorDialog> createState() => _ProfileEditorDialogState();
}

class _ProfileEditorDialogState extends State<_ProfileEditorDialog> {
  FerrumController get _c => widget.controller;

  late final _name = TextEditingController(
    text: _c.authSession.displayName.trim(),
  );
  late final _status = TextEditingController(text: _c.profileThought);
  late final _bio = TextEditingController(text: _c.profileBio);
  late String _color = _c.profileBannerColor.trim().isEmpty
      ? _bannerColors.first
      : _c.profileBannerColor.trim();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _status.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool cover}) async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    final cropped = await showAvatarCropDialog(
      context,
      path,
      palette: _c.palette,
      title: cover ? tr('Cắt ảnh bìa', 'Crop cover') : null,
      aspectRatio: cover ? 3 : 1,
    );
    if (cropped == null || !mounted) return;
    cover ? _c.setProfileBannerPath(cropped) : _c.setProfileAvatarPath(cropped);
    setState(() {});
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final name = _name.text.trim();
    if (name.isNotEmpty) _c.updateDisplayName(name);
    final ok = await _c.updateCloudProfile(
      displayName: name.isEmpty ? null : name,
      bannerColor: _color,
      thought: _status.text.trim(),
      bio: _bio.text.trim(),
    );
    if (!mounted) return;
    if (!ok && _c.authSession.authenticated) {
      setState(() {
        _saving = false;
        _error = tr(
          'Mới lưu trên máy này. Kiểm tra mạng rồi bấm lưu lại để mọi người cùng thấy.',
          'Saved on this device only. Check your connection and save again so others can see it.',
        );
      });
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = _c.palette;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final preview = _buildPreview(p);
    final form = _buildForm(p);
    return SpyDialog(
      palette: p,
      title: tr('Sửa hồ sơ', 'Edit profile'),
      width: wide ? 780 : 460,
      dismissible: !_saving,
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: preview),
                const SizedBox(width: 28),
                Expanded(child: form),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [preview, const SizedBox(height: 24), form],
            ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Lưu thay đổi', 'Save changes'),
          primary: true,
          busy: _saving,
          onTap: _saving ? null : _save,
        ),
      ],
    );
  }

  Widget _buildPreview(SpyPalette p) {
    final name = _name.text.trim();
    final shown = name.isNotEmpty ? name : _c.authSession.displayName.trim();
    final handle = _c.profileUsername.trim();
    return SpyProfileCard(
      palette: p,
      background: p.dialogSurface,
      name: shown.isEmpty ? tr('Khách', 'Guest') : shown,
      handle: handle.isNotEmpty
          ? handle
          : shown.toLowerCase().replaceAll(RegExp(r'\s+'), ''),
      avatar: _c.profileAvatarPath,
      banner: _c.profileBannerPath,
      bannerColor: spyHexColor(_color),
      status: _status.text.trim(),
      bio: _bio.text.trim(),
      online: true,
      actions: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          SpyPillButton(
            palette: p,
            label: tr('Đổi ảnh', 'Change picture'),
            height: 44,
            onTap: _saving ? null : () => _pick(cover: false),
          ),
          SpyPillButton(
            palette: p,
            label: tr('Đổi bìa', 'Change cover'),
            height: 44,
            onTap: _saving ? null : () => _pick(cover: true),
          ),
        ],
      ),
    );
  }

  Widget _buildForm(SpyPalette p) {
    final hasCover = spyProfileImage(_c.profileBannerPath) != null;
    void refresh(String _) => setState(() {});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SpyField(
          palette: p,
          controller: _name,
          label: tr('Tên hiển thị', 'Display name'),
          maxLength: 40,
          enabled: !_saving,
          onChanged: refresh,
        ),
        const SizedBox(height: 16),
        SpyField(
          palette: p,
          controller: _status,
          label: tr('Trạng thái ngắn', 'Short status'),
          hint: tr('vd: Đang nghe nhạc đêm', 'e.g. Up late with music'),
          maxLength: 80,
          enabled: !_saving,
          onChanged: refresh,
        ),
        const SizedBox(height: 16),
        SpyField(
          palette: p,
          controller: _bio,
          label: tr('Giới thiệu', 'Bio'),
          hint: tr(
            'Vài dòng về gu nhạc của bạn',
            'A few lines about your music taste',
          ),
          maxLines: 3,
          maxLength: 240,
          enabled: !_saving,
          onChanged: refresh,
        ),
        if (_error != null) SpyDialogError(palette: p, message: _error!),
        // Đã có ảnh bìa thì màu nằm khuất bên dưới, không cần chọn.
        if (!hasCover) ...[
          const SizedBox(height: 16),
          SpyFieldLabel(palette: p, label: tr('Màu bìa', 'Cover color')),
          Wrap(
            children: [
              for (final (index, hex) in _bannerColors.indexed)
                Semantics(
                  button: true,
                  selected: _color == hex,
                  label: tr('Màu ${index + 1}', 'Color ${index + 1}'),
                  child: InkWell(
                    onTap: () => setState(() => _color = hex),
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: 44,
                      child: Center(
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: spyHexColor(hex),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _color == hex ? p.textPrimary : p.border,
                              width: _color == hex ? 2.5 : 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
