import 'dart:io';

import 'package:flutter/services.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

Future<void> showSupportTicketDialog(
  BuildContext context,
  FerrumController controller, {
  String category = 'bug',
}) => showDialog<void>(
  context: context,
  builder: (_) =>
      _SupportTicketDialog(controller: controller, category: category),
);

Future<void> showRestoreBackupDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _RestoreBackupDialog(controller: controller),
);

Future<void> showChangePasswordDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _ChangePasswordDialog(controller: controller),
);

Future<void> confirmLogoutAllDevices(
  BuildContext context,
  FerrumController controller,
) async {
  final confirmed = await showSpyConfirm(
    context,
    palette: controller.palette,
    title: 'Đăng xuất mọi thiết bị?',
    message:
        'Mọi máy đang đăng nhập, kể cả máy này, sẽ phải đăng nhập lại bằng '
        'mật khẩu.',
    confirmLabel: 'Đăng xuất tất cả',
  );
  if (confirmed) await controller.logoutAllDevices();
}

/// App chưa tự xóa được dữ liệu trên đám mây, nên hướng người dùng gửi yêu cầu.
Future<void> showDeleteAccountDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (ctx) {
    final p = controller.palette;
    return SpyDialog(
      palette: p,
      title: 'Xóa tài khoản?',
      subtitle:
          'Để xóa hồ sơ và dữ liệu trên đám mây, hãy gửi yêu cầu cho đội hỗ '
          'trợ. Dữ liệu đã xóa sẽ không khôi phục được.',
      actions: [
        SpyPillButton(
          palette: p,
          label: 'Hủy',
          height: 44,
          onTap: () => Navigator.of(ctx).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: 'Gửi yêu cầu xóa',
          danger: true,
          height: 44,
          onTap: () {
            Navigator.of(ctx).pop();
            showSupportTicketDialog(context, controller, category: 'account');
          },
        ),
      ],
    );
  },
);

Future<void> showShortcutsDialog(BuildContext context, SpyPalette palette) =>
    showDialog<void>(
      context: context,
      builder: (_) => SpyDialog(
        palette: palette,
        title: 'Phím tắt',
        body: Column(
          children: [
            for (final (action, keys) in const [
              ('Phát hoặc tạm dừng', 'Space'),
              ('Bài trước, bài tiếp', 'Ctrl ← →'),
              ('Tăng, giảm âm lượng', 'Ctrl ↑ ↓'),
              ('Tắt hoặc bật tiếng', 'M'),
              ('Mở tìm kiếm', 'Ctrl K'),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        action,
                        style: TextStyle(
                          fontSize: 16,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          keys,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );

class _ErrorText extends StatelessWidget {
  const _ErrorText({required this.palette, required this.message});

  final SpyPalette palette;
  final String? message;

  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
            message!,
            style: TextStyle(fontSize: 14, color: palette.danger),
          ),
        );
}

class _SupportTicketDialog extends StatefulWidget {
  const _SupportTicketDialog({
    required this.controller,
    required this.category,
  });

  final FerrumController controller;
  final String category;

  @override
  State<_SupportTicketDialog> createState() => _SupportTicketDialogState();
}

class _SupportTicketDialogState extends State<_SupportTicketDialog> {
  static const _categories = [
    ('bug', 'Lỗi ứng dụng'),
    ('account', 'Tài khoản'),
    ('security', 'Bảo mật'),
    ('feature', 'Góp ý'),
    ('other', 'Khác'),
  ];

  late final TextEditingController _emailCtrl = TextEditingController(
    text: widget.controller.authSession.email,
  );
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _bodyCtrl = TextEditingController();
  late String _category = widget.category;
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final c = widget.controller;
    final ticketId = await c.submitSupportTicket(
      email: _emailCtrl.text,
      category: _category,
      title: _titleCtrl.text,
      description: _bodyCtrl.text,
    );
    if (!mounted) return;
    if (ticketId != null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _sending = false;
      _error = c.statusNotice ?? 'Không gửi được yêu cầu.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    return SpyDialog(
      palette: p,
      title: 'Gửi yêu cầu hỗ trợ',
      dismissible: !_sending,
      width: 500,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyFieldLabel(palette: p, label: 'Bạn cần giúp về việc gì?'),
          Wrap(
            children: [
              for (final (id, label) in _categories)
                SpyChoicePill(
                  palette: p,
                  label: label,
                  selected: _category == id,
                  onTap: () => setState(() => _category = id),
                ),
            ],
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _emailCtrl,
            label: 'Email liên hệ',
            hint: 'you@example.com',
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _titleCtrl,
            label: 'Tiêu đề',
            hint: 'Ít nhất 4 ký tự',
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _bodyCtrl,
            label: 'Nội dung',
            hint: 'Mô tả chi tiết, ít nhất 10 ký tự',
            maxLines: 4,
          ),
          _ErrorText(palette: p, message: _error),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: 'Hủy',
          height: 44,
          onTap: _sending ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: _sending ? 'Đang gửi' : 'Gửi yêu cầu',
          primary: true,
          busy: _sending,
          height: 44,
          onTap: _send,
        ),
      ],
    );
  }
}

class _RestoreBackupDialog extends StatefulWidget {
  const _RestoreBackupDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_RestoreBackupDialog> createState() => _RestoreBackupDialogState();
}

class _RestoreBackupDialogState extends State<_RestoreBackupDialog> {
  late final TextEditingController _pathCtrl = TextEditingController(
    text: widget.controller.lastBackupFilePath ?? '',
  );
  final TextEditingController _jsonCtrl = TextEditingController();
  String? _error;
  bool _restoring = false;

  @override
  void dispose() {
    _pathCtrl.dispose();
    _jsonCtrl.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (mounted && data?.text != null) _jsonCtrl.text = data!.text!;
  }

  Future<void> _restore() async {
    setState(() {
      _restoring = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      var raw = _jsonCtrl.text.trim();
      final path = _pathCtrl.text.trim();
      if (raw.isEmpty && path.isNotEmpty) raw = await File(path).readAsString();
      if (raw.isEmpty) {
        throw const FormatException(
          'Hãy nhập đường dẫn file hoặc dán nội dung sao lưu.',
        );
      }
      final message = await widget.controller.importBackupJson(raw);
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _error = e is FormatException ? e.message : 'Không khôi phục được: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    return SpyDialog(
      palette: p,
      title: 'Khôi phục từ file',
      subtitle: 'Nhập lại album và bài hát từ file sao lưu .json.',
      dismissible: !_restoring,
      width: 500,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyField(
            palette: p,
            controller: _pathCtrl,
            label: 'Đường dẫn file',
            hint: r'C:\Users\...\spytify-backup.json',
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _jsonCtrl,
            label: 'Hoặc dán nội dung sao lưu',
            maxLines: 5,
            suffix: IconButton(
              tooltip: 'Dán',
              onPressed: _paste,
              color: p.textSecondary,
              iconSize: 20,
              icon: const Icon(Icons.content_paste_rounded),
            ),
          ),
          _ErrorText(palette: p, message: _error),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: 'Hủy',
          height: 44,
          onTap: _restoring ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: _restoring ? 'Đang khôi phục' : 'Khôi phục',
          primary: true,
          busy: _restoring,
          height: 44,
          onTap: _restore,
        ),
      ],
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final TextEditingController _currentCtrl = TextEditingController();
  final TextEditingController _newCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();
  String? _error;
  bool _saving = false;
  bool _otpBusy = false;
  bool _otpSent = false;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  (String, Color, double) _strength(SpyPalette p) {
    final password = _newCtrl.text;
    final score = [
      password.length >= 6,
      password.length >= 10,
      password.contains(RegExp('[A-Z]')) && password.contains(RegExp('[a-z]')),
      password.contains(RegExp(r'\d')),
      password.contains(RegExp('[^A-Za-z0-9]')),
    ].where((passed) => passed).length;
    if (score <= 2) return ('Yếu', p.danger, 0.33);
    if (score == 3) return ('Trung bình', p.warning, 0.66);
    return ('Mạnh', p.success, 1);
  }

  Future<void> _sendOtp() async {
    final c = widget.controller;
    setState(() {
      _otpBusy = true;
      _error = null;
    });
    final sent = await c.sendOtpEmail(c.authSession.email);
    if (!mounted) return;
    setState(() {
      _otpBusy = false;
      _otpSent = sent;
      if (!sent) _error = c.statusNotice ?? 'Không gửi được mã xác nhận.';
    });
  }

  Future<void> _save() async {
    if (_newCtrl.text != _confirmCtrl.text) {
      setState(() => _error = 'Hai ô mật khẩu mới chưa giống nhau.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.controller.changePassword(
      currentPassword: _currentCtrl.text,
      newPassword: _newCtrl.text,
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
    final (strengthLabel, strengthColor, strengthValue) = _strength(p);
    return SpyDialog(
      palette: p,
      title: 'Đổi mật khẩu',
      dismissible: !_saving,
      width: 420,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.controller.authSession.email.trim().isNotEmpty) ...[
            SpyFieldLabel(palette: p, label: 'Mã xác nhận qua email'),
            Row(
              children: [
                Expanded(
                  child: SpyField(
                    palette: p,
                    controller: _otpCtrl,
                    hint: '6 số',
                    maxLength: 6,
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 10),
                SpyPillButton(
                  palette: p,
                  label: _otpSent ? 'Gửi lại' : 'Gửi mã',
                  busy: _otpBusy,
                  height: 44,
                  onTap: _sendOtp,
                ),
              ],
            ),
            const SizedBox(height: 18),
          ],
          SpyField(
            palette: p,
            controller: _currentCtrl,
            label: 'Mật khẩu hiện tại',
            hint: 'Bỏ trống nếu đăng nhập bằng Google',
            obscure: true,
          ),
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _newCtrl,
            label: 'Mật khẩu mới',
            obscure: true,
            onChanged: (_) => setState(() {}),
          ),
          if (_newCtrl.text.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    value: strengthValue,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(3),
                    backgroundColor: p.surfaceElevated,
                    color: strengthColor,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  strengthLabel,
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          SpyField(
            palette: p,
            controller: _confirmCtrl,
            label: 'Nhập lại mật khẩu mới',
            obscure: true,
          ),
          _ErrorText(palette: p, message: _error),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: 'Hủy',
          height: 44,
          onTap: _saving ? null : () => Navigator.of(context).pop(),
        ),
        SpyPillButton(
          palette: p,
          label: _saving ? 'Đang lưu' : 'Lưu mật khẩu',
          primary: true,
          busy: _saving,
          height: 44,
          onTap: _save,
        ),
      ],
    );
  }
}
