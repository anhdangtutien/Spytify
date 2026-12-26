import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';

/// Hỏi mã 2FA sau khi Google đã nhận ra tài khoản. Trả về true khi đã đăng nhập.
Future<bool> showGoogleTwoFactorDialog(
  BuildContext context,
  FerrumController controller,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _GoogleTwoFactorDialog(controller: controller),
    ) ??
    false;

class _GoogleTwoFactorDialog extends StatefulWidget {
  const _GoogleTwoFactorDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_GoogleTwoFactorDialog> createState() => _GoogleTwoFactorDialogState();
}

class _GoogleTwoFactorDialogState extends State<_GoogleTwoFactorDialog> {
  final _code = TextEditingController();
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  bool get _ready => RegExp(r'^\d{6}$').hasMatch(_code.text.trim());

  Future<void> _submit() async {
    if (!_ready || _checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    final error = await widget.controller.completeGoogleTwoFactor(_code.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _checking = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    return SpyDialog(
      palette: p,
      title: tr('Nhập mã 2FA', 'Enter your 2FA code'),
      subtitle: tr(
        'Tài khoản này bật xác thực hai bước. Mở ứng dụng xác thực để lấy mã 6 số.',
        'This account uses two-step verification. Open your authenticator app to get the 6-digit code.',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyField(
            palette: p,
            controller: _code,
            label: tr('Mã 6 số', '6-digit code'),
            autofocus: true,
            enabled: !_checking,
            maxLength: 6,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) SpyDialogError(palette: p, message: _error!),
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Hủy', 'Cancel'),
          height: 44,
          onTap: () => Navigator.of(context).pop(false),
        ),
        SpyPillButton(
          palette: p,
          label: tr('Đăng nhập', 'Sign in'),
          primary: true,
          busy: _checking,
          height: 44,
          onTap: _ready ? _submit : null,
        ),
      ],
    );
  }
}
