import 'dart:async';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/pixel_portrait.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Gửi hồ sơ nghệ sĩ để admin duyệt.
Future<void> showArtistApplyDialog(
  BuildContext context,
  FerrumController controller,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _ArtistApplyDialog(controller: controller),
  );
  if (name == null) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        tr(
          'Đã gửi hồ sơ "$name", chờ admin duyệt.',
          'Sent the "$name" profile. An admin will review it.',
        ),
      ),
    ),
  );
}

/// Gửi câu hỏi hoặc báo lỗi về Spytify Artist cho admin.
Future<void> showArtistTicketDialog(
  BuildContext context,
  FerrumController controller,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final id = await showDialog<String>(
    context: context,
    builder: (_) => _ArtistTicketDialog(controller: controller),
  );
  if (id == null) return;
  messenger.showSnackBar(
    SnackBar(content: Text(tr('Đã gửi ticket ($id).', 'Ticket sent ($id).'))),
  );
}

class _FormError extends StatelessWidget {
  const _FormError({required this.palette, required this.message});

  final SpyPalette palette;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(fontSize: 14, color: palette.danger),
      ),
    ),
  );
}

class _ArtistApplyDialog extends StatefulWidget {
  const _ArtistApplyDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_ArtistApplyDialog> createState() => _ArtistApplyDialogState();
}

class _ArtistApplyDialogState extends State<_ArtistApplyDialog> {
  final _name = TextEditingController();
  final _avatar = TextEditingController();
  final _bio = TextEditingController();
  Timer? _previewTimer;
  String _preview = '';
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _previewTimer?.cancel();
    _name.dispose();
    _avatar.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    _previewTimer?.cancel();
    setState(() {
      _avatar.text = path;
      _preview = path;
    });
  }

  /// Đợi gõ xong link rồi mới tải ảnh xem trước.
  void _onAvatarChanged(String value) {
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _preview = value.trim());
    });
  }

  Future<void> _submit() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final name = _name.text.trim();
    String? error;
    try {
      error = await widget.controller.submitArtistProfile(
        stageName: name,
        bio: _bio.text.trim(),
        avatarPathOrUrl: _avatar.text.trim(),
      );
    } catch (_) {
      error = tr(
        'Chưa gửi được hồ sơ. Kiểm tra mạng rồi thử lại.',
        "Couldn't send your profile. Check your connection and try again.",
      );
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(name);
      return;
    }
    setState(() {
      _sending = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final phone = MediaQuery.sizeOf(context).width < 760;
    final ready = _name.text.trim().length >= 2;

    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SpyField(
          palette: p,
          controller: _name,
          label: tr('Tên nghệ sĩ', 'Artist name'),
          enabled: !_sending,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        SpyFieldLabel(palette: p, label: tr('Ảnh đại diện', 'Profile picture')),
        Row(
          children: [
            SpyPillButton(
              palette: p,
              label: tr('Chọn ảnh', 'Choose'),
              icon: Icons.upload_rounded,
              onTap: _sending ? null : _pickAvatar,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SpyField(
                palette: p,
                controller: _avatar,
                hint: phone
                    ? tr('Hoặc link', 'Or a link')
                    : tr('Hoặc dán link ảnh', 'Or paste a picture link'),
                enabled: !_sending,
                keyboardType: TextInputType.url,
                onChanged: _onAvatarChanged,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SpyField(
          palette: p,
          controller: _bio,
          label: tr('Giới thiệu', 'About'),
          hint: tr(
            'Bạn làm thể loại nào, đã phát hành gì...',
            'Your genre, what you have released...',
          ),
          enabled: !_sending,
          maxLines: 4,
        ),
        if (_error != null) _FormError(palette: p, message: _error!),
      ],
    );
    final preview = _ArtistPreview(
      controller: c,
      name: _name.text.trim(),
      picture: _preview,
      portraitSize: phone ? 120 : 224,
    );

    return SpyDialog(
      palette: p,
      width: 760,
      dismissible: !_sending,
      title: tr('Đăng ký Artist', 'Become an Artist'),
      subtitle: tr(
        'Admin duyệt hồ sơ xong là bạn đăng được nhạc lên Spytify.',
        'Once an admin approves your profile, you can publish music on Spytify.',
      ),
      body: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [preview, const SizedBox(height: 16), form],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: form),
                const SizedBox(width: 24),
                SizedBox(width: 264, child: preview),
              ],
            ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          onTap: _sending ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: tr('Gửi hồ sơ', 'Send profile'),
          primary: true,
          busy: _sending,
          onTap: ready ? _submit : null,
        ),
      ],
    );
  }
}

/// Cho thấy trang nghệ sĩ sẽ trông ra sao với tên và ảnh vừa nhập.
class _ArtistPreview extends StatelessWidget {
  const _ArtistPreview({
    required this.controller,
    required this.name,
    required this.picture,
    required this.portraitSize,
  });

  final FerrumController controller;
  final String name;
  final String picture;
  final double portraitSize;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.canvas,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: SpyPixelPortrait(
                controller: controller,
                size: portraitSize,
                source: picture,
                cell: portraitSize < 160 ? 3 : 4,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              name.isEmpty ? tr('Tên của bạn', 'Your name') : name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: spyDisplayStyle(p, size: 30, weight: FontWeight.w800),
            ),
            Text(
              tr('Xem trước trang của bạn', 'Preview of your page'),
              style: TextStyle(fontSize: 14, color: p.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistTicketDialog extends StatefulWidget {
  const _ArtistTicketDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_ArtistTicketDialog> createState() => _ArtistTicketDialogState();
}

class _ArtistTicketDialogState extends State<_ArtistTicketDialog> {
  late final _email = TextEditingController(
    text: widget.controller.authSession.authenticated
        ? widget.controller.authSession.email
        : '',
  );
  final _title = TextEditingController(
    text: tr('Hỗ trợ Spytify Artist', 'Spytify Artist support'),
  );
  final _message = TextEditingController();
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _email.dispose();
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final title = _title.text.trim();
    String? id;
    try {
      id = await widget.controller.submitSupportTicket(
        email: _email.text.trim(),
        category: 'artist',
        title: title.isEmpty
            ? tr('Hỗ trợ Spytify Artist', 'Spytify Artist support')
            : title,
        description: _message.text.trim(),
      );
    } catch (_) {
      // Báo lỗi bên dưới, giữ nguyên nội dung đã viết.
    }
    if (!mounted) return;
    if (id != null) {
      Navigator.of(context).pop(id);
      return;
    }
    setState(() {
      _sending = false;
      _error = tr(
        'Chưa gửi được ticket. Kiểm tra mạng rồi thử lại.',
        "Couldn't send the ticket. Check your connection and try again.",
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final ready =
        _email.text.trim().isNotEmpty && _message.text.trim().isNotEmpty;
    return SpyDialog(
      palette: p,
      width: 480,
      dismissible: !_sending,
      title: tr('Gửi ticket', 'Send a ticket'),
      subtitle: tr(
        'Hỏi về hồ sơ Artist hoặc báo lỗi khi đăng nhạc. Để lại email để admin liên hệ lại.',
        'Ask about your Artist profile or report a publishing problem. Leave an email so an admin can reach you.',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyField(
            palette: p,
            controller: _email,
            label: 'Email',
            enabled: !_sending,
            keyboardType: TextInputType.emailAddress,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          SpyField(
            palette: p,
            controller: _title,
            label: tr('Tiêu đề', 'Subject'),
            enabled: !_sending,
          ),
          const SizedBox(height: 16),
          SpyField(
            palette: p,
            controller: _message,
            label: tr('Nội dung', 'Message'),
            hint: tr('Bạn đang gặp chuyện gì?', 'What do you need help with?'),
            enabled: !_sending,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
          ),
          if (_error != null) _FormError(palette: p, message: _error!),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          onTap: _sending ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: tr('Gửi ticket', 'Send ticket'),
          primary: true,
          busy: _sending,
          onTap: ready ? _submit : null,
        ),
      ],
    );
  }
}
