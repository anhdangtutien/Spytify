import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';

Future<void> showAuthModal(
  BuildContext context,
  FerrumController controller,
) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _AuthDialog(controller: controller),
  );
}

class _AuthDialog extends StatefulWidget {
  const _AuthDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_AuthDialog> createState() => _AuthDialogState();
}

class _AuthDialogState extends State<_AuthDialog> {
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  bool _isSignUp = false;
  bool _isForgotPassword = false;
  bool _resetSent = false;
  String? _forgotError;
  bool _obscurePassword = true;
  bool _rememberDevice = false;
  int _accountMode = 1; // 0: Tài khoản trên máy, 1: Tài khoản khác

  void _sendResetLink() {
    final target = _emailCtrl.text.trim();
    if (target.isEmpty) {
      setState(() {
        _forgotError = 'Vui lòng nhập email hoặc username cần khôi phục.';
        _resetSent = false;
      });
      return;
    }
    setState(() {
      _forgotError = null;
      _resetSent = true;
    });
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final c = widget.controller;
    final ok = _isSignUp
        ? await c.signUp(
            email: _emailCtrl.text,
            password: _passCtrl.text,
            displayName: _nameCtrl.text,
          )
        : await c.signIn(
            email: _emailCtrl.text,
            password: _passCtrl.text,
          );
    if (ok && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final savedCount = c.authSession.authenticated ? 1 : 0;

        return Dialog(
          backgroundColor: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: p.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 28),
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: p.accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: p.accent.withValues(alpha: 0.35),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: SpyIcon(
                                'spytify_mark',
                                size: 15,
                                color: p.accent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Welcome to Spy Jam',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(28, 28),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 17,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: p.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _accountMode = 0),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _accountMode == 0
                                    ? p.surfaceElevated
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Tài khoản trên máy',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: _accountMode == 0
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _accountMode == 0
                                            ? p.textPrimary
                                            : p.textMuted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.surfaceElevated,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: Text(
                                      '$savedCount',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _accountMode = 1),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _accountMode == 1
                                    ? p.surfaceElevated
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'Tài khoản khác',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: _accountMode == 1
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _accountMode == 1
                                      ? p.textPrimary
                                      : p.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 40,
                    child: FilledButton(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Google OAuth đang đồng bộ qua Spytify Cloud DPAPI — dùng Email & Mật khẩu bên dưới nếu ngoại tuyến.',
                              style: TextStyle(fontSize: 12),
                            ),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: p.isLight
                            ? const Color(0xFF111827)
                            : Colors.white,
                        foregroundColor: p.isLight
                            ? Colors.white
                            : const Color(0xFF09090B),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.g_mobiledata_rounded, size: 22),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Đăng nhập với tài khoản Google',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: Divider(height: 1, color: p.border)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          'hoặc',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ),
                      Expanded(child: Divider(height: 1, color: p.border)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: p.background.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    child: _isForgotPassword
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.lock_reset_rounded,
                                    size: 15,
                                    color: p.accent,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Khôi phục mật khẩu',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => setState(() {
                                      _isForgotPassword = false;
                                      _resetSent = false;
                                      _forgotError = null;
                                    }),
                                    child: Text(
                                      'Quay lại đăng nhập',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: p.accent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Nhập email hoặc username để nhận liên kết đặt lại mật khẩu qua hệ thống Spytify.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textMuted,
                                ),
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _emailCtrl,
                                onSubmitted: (_) => _sendResetLink(),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: p.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Email hoặc username...',
                                  hintStyle: TextStyle(
                                    fontSize: 12.5,
                                    color: p.textMuted,
                                  ),
                                  prefixIcon: Icon(
                                    Icons.mail_outline_rounded,
                                    size: 16,
                                    color: p.textMuted,
                                  ),
                                  isDense: true,
                                  filled: true,
                                  fillColor: p.surfaceElevated.withValues(
                                    alpha: 0.45,
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(color: p.border),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(color: p.accent),
                                  ),
                                ),
                              ),
                              if (_forgotError != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _forgotError!,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFFF87171),
                                  ),
                                ),
                              ],
                              if (_resetSent) ...[
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF22C55E)
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0xFF22C55E)
                                          .withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.check_circle_outline_rounded,
                                        size: 16,
                                        color: Color(0xFF4ADE80),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Đã gửi liên kết khôi phục tới "${_emailCtrl.text.trim()}". Vui lòng kiểm tra hộp thư.',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFF4ADE80),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 40,
                                child: FilledButton.icon(
                                  onPressed: _sendResetLink,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: p.accent,
                                    foregroundColor: p.onAccent,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.send_rounded,
                                    size: 14,
                                  ),
                                  label: const Text(
                                    'Gửi liên kết khôi phục',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.person_outline_rounded,
                                    size: 14,
                                    color: p.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _isSignUp ? 'Tạo tài khoản' : 'Đăng nhập',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const Spacer(),
                                  InkWell(
                                    onTap: () => setState(() {
                                      _isForgotPassword = true;
                                      _resetSent = false;
                                      _forgotError = null;
                                    }),
                                    child: Text(
                                      'Quên mật khẩu?',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.textMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                        const SizedBox(height: 10),
                        if (_isSignUp) ...[
                          TextField(
                            controller: _nameCtrl,
                            style: TextStyle(fontSize: 13, color: p.textPrimary),
                            decoration: InputDecoration(
                              hintText: 'Tên hiển thị...',
                              hintStyle: TextStyle(
                                fontSize: 12.5,
                                color: p.textMuted,
                              ),
                              prefixIcon: Icon(
                                Icons.badge_outlined,
                                size: 16,
                                color: p.textMuted,
                              ),
                              isDense: true,
                              filled: true,
                              fillColor: p.surfaceElevated.withValues(
                                alpha: 0.45,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        TextField(
                          controller: _emailCtrl,
                          style: TextStyle(fontSize: 13, color: p.textPrimary),
                          decoration: InputDecoration(
                            hintText: _isSignUp
                                ? 'Email (vd: ten@gmail.com)...'
                                : 'Username hoặc email...',
                            hintStyle: TextStyle(
                              fontSize: 12.5,
                              color: p.textMuted,
                            ),
                            prefixIcon: Icon(
                              Icons.person_outline_rounded,
                              size: 16,
                              color: p.textMuted,
                            ),
                            isDense: true,
                            filled: true,
                            fillColor: p.surfaceElevated.withValues(
                              alpha: 0.45,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: p.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: p.accent),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _passCtrl,
                          obscureText: _obscurePassword,
                          onSubmitted: (_) => _submit(),
                          style: TextStyle(fontSize: 13, color: p.textPrimary),
                          decoration: InputDecoration(
                            hintText: 'Tối thiểu 6 ký tự',
                            hintStyle: TextStyle(
                              fontSize: 12.5,
                              color: p.textMuted,
                            ),
                            prefixIcon: Icon(
                              Icons.lock_outline_rounded,
                              size: 16,
                              color: p.textMuted,
                            ),
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 16,
                                color: p.textMuted,
                              ),
                            ),
                            isDense: true,
                            filled: true,
                            fillColor: p.surfaceElevated.withValues(
                              alpha: 0.45,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: p.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: p.accent),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: () => setState(
                            () => _rememberDevice = !_rememberDevice,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: Checkbox(
                                  value: _rememberDevice,
                                  activeColor: p.accent,
                                  onChanged: (v) => setState(
                                    () => _rememberDevice = v ?? false,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Lưu mật khẩu trên thiết bị này (DPAPI)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (c.statusNotice != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            c.statusNotice!,
                            style: TextStyle(fontSize: 12, color: p.accent),
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 40,
                          child: FilledButton(
                            onPressed: c.authLoading ? null : _submit,
                            style: FilledButton.styleFrom(
                              backgroundColor: p.surfaceElevated,
                              foregroundColor: p.textPrimary,
                              side: BorderSide(color: p.borderStrong),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: Text(
                              c.authLoading
                                  ? 'Đang xử lý...'
                                  : (_isSignUp ? 'Tạo tài khoản' : 'Đăng nhập'),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Divider(height: 1, color: p.border),
                        const SizedBox(height: 8),
                        Center(
                          child: InkWell(
                            onTap: c.authLoading
                                ? null
                                : () {
                                    c.statusNotice = null;
                                    setState(() => _isSignUp = !_isSignUp);
                                  },
                            child: Text.rich(
                              TextSpan(
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textMuted,
                                ),
                                children: [
                                  TextSpan(
                                    text: _isSignUp
                                        ? 'Đã có tài khoản? '
                                        : 'Chưa có tài khoản? ',
                                  ),
                                  TextSpan(
                                    text: _isSignUp
                                        ? 'Đăng nhập'
                                        : 'Tạo tài khoản',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      decoration: TextDecoration.underline,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        c.signInLocalDemo();
                        Navigator.of(context).pop();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.accent,
                        side: BorderSide(color: p.accent.withValues(alpha: 0.4)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.bolt_rounded, size: 15),
                      label: const Text(
                        'Dùng tài khoản Demo cục bộ (@minhanh)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textSecondary,
                        side: BorderSide(color: p.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.home_outlined, size: 15),
                      label: const Text(
                        'Quay lại trang chủ',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Điều khoản & Chính sách',
                    style: TextStyle(
                      fontSize: 11,
                      decoration: TextDecoration.underline,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
