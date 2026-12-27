import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/google_two_factor_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

Future<void> showAuthModal(
  BuildContext context,
  FerrumController controller,
) async {
  // Thông báo cũ của trang khác sẽ bị hiểu nhầm là lỗi đăng nhập.
  controller.statusNotice = null;
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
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
  final TextEditingController _otpCtrl = TextEditingController();
  final TextEditingController _signUpOtpCtrl = TextEditingController();
  final TextEditingController _login2faCtrl = TextEditingController();
  final TextEditingController _newPassCtrl = TextEditingController();
  final TextEditingController _confirmPassCtrl = TextEditingController();
  bool _isSignUp = false;
  bool _signUpOtpSent = false;
  bool _signUpOtpBusy = false;
  bool _isForgotPassword = false;
  bool _resetSent = false;
  bool _use2faReset = false;
  bool _needs2fa = false;
  bool _forgotBusy = false;
  bool _resetComplete = false;
  AccountLookupDto? _lookedUpAccount;
  String? _forgotError;
  bool _obscurePassword = true;
  bool _rememberDevice = false;
  int _accountMode = 1; // 0: Tài khoản trên máy, 1: Tài khoản khác
  SavedAccountEntry? _selectedSavedAccount;

  Future<void> _submitSavedPassword() async {
    final acc = _selectedSavedAccount;
    if (acc == null) return;
    final c = widget.controller;
    final ok = await c.signIn(
      email: acc.identifier,
      password: _passCtrl.text,
      rememberPassword: _rememberDevice,
      totpCode: _needs2fa ? _login2faCtrl.text.trim() : null,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else if (c.statusNotice?.contains('REQUIRES_2FA') == true) {
      setState(() => _needs2fa = true);
    }
  }

  Future<void> _sendResetLink() async {
    if (_forgotBusy) return;
    final target = _emailCtrl.text.trim();
    if (target.isEmpty) {
      setState(() {
        _forgotError = tr(
          'Vui lòng nhập email hoặc username cần khôi phục.',
          'Enter the email or username to recover.',
        );
        _resetSent = false;
      });
      return;
    }
    setState(() {
      _forgotBusy = true;
      _forgotError = null;
      _resetComplete = false;
    });
    final lookup = await widget.controller.lookupAccount(target);
    if (!mounted) return;
    if (lookup != null && !lookup.found) {
      setState(() {
        _forgotBusy = false;
        _forgotError = tr(
          'Không tìm thấy tài khoản phù hợp.',
          'No matching account.',
        );
        _resetSent = false;
        _lookedUpAccount = null;
      });
      return;
    }
    _lookedUpAccount = lookup;

    if (!target.contains('@')) {
      final masked = lookup?.maskedEmail ?? '';
      if (lookup != null && lookup.has2Fa) {
        setState(() {
          _forgotBusy = false;
          _use2faReset = true;
          _resetSent = true;
          _forgotError = null;
        });
        return;
      }
      setState(() {
        _forgotBusy = false;
        _resetSent = false;
        _forgotError = masked.isNotEmpty
            ? tr(
                'Vui lòng nhập đầy đủ email ($masked) để nhận mã OTP khôi phục.',
                'Enter the full email ($masked) to get a recovery code.',
              )
            : tr(
                'Vui lòng nhập địa chỉ email để nhận mã OTP.',
                'Enter your email address to get a code.',
              );
      });
      return;
    }

    final ok = await widget.controller.sendOtpEmail(target, createUser: false);
    if (!mounted) return;
    setState(() {
      _forgotBusy = false;
      _use2faReset = false;
      _forgotError = ok
          ? null
          : (widget.controller.statusNotice ??
                tr(
                  'Không gửi được email OTP.',
                  "Couldn't send the code by email.",
                ));
      _resetSent = ok;
    });
  }

  Future<void> _submitResetPassword() async {
    if (_forgotBusy) return;
    final code = _otpCtrl.text.trim();
    final newPass = _newPassCtrl.text;
    final confirmPass = _confirmPassCtrl.text;
    if (code.length < 6) {
      setState(
        () => _forgotError = tr(
          'Vui lòng nhập mã 6 chữ số.',
          'Enter the 6-digit code.',
        ),
      );
      return;
    }
    if (newPass.length < 6) {
      setState(
        () => _forgotError = tr(
          'Mật khẩu mới phải có ít nhất 6 ký tự.',
          'The new password needs at least 6 characters.',
        ),
      );
      return;
    }
    if (newPass != confirmPass) {
      setState(
        () => _forgotError = tr(
          'Mật khẩu xác nhận không khớp.',
          "The passwords don't match.",
        ),
      );
      return;
    }
    setState(() {
      _forgotBusy = true;
      _forgotError = null;
    });
    final String? err;
    if (_use2faReset && (_lookedUpAccount?.userId.isNotEmpty ?? false)) {
      err = await widget.controller.resetPasswordWith2fa(
        userId: _lookedUpAccount!.userId,
        totpCode: code,
        newPassword: newPass,
      );
    } else {
      err = await widget.controller.resetPasswordWithOtp(
        email: _emailCtrl.text.trim(),
        otpCode: code,
        newPassword: newPass,
        userId: _lookedUpAccount?.userId,
      );
    }
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _forgotBusy = false;
        _forgotError = err;
      });
      return;
    }
    _passCtrl.clear();
    _otpCtrl.clear();
    _newPassCtrl.clear();
    _confirmPassCtrl.clear();
    setState(() {
      _forgotBusy = false;
      _resetComplete = true;
      _resetSent = false;
      _isForgotPassword = false;
      _forgotError = null;
    });
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    _otpCtrl.dispose();
    _signUpOtpCtrl.dispose();
    _login2faCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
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
            rememberPassword: _rememberDevice,
            totpCode: _needs2fa ? _login2faCtrl.text.trim() : null,
          );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else if (c.statusNotice?.contains('REQUIRES_2FA') == true) {
      setState(() => _needs2fa = true);
    }
  }

  Future<bool> _signInWithGoogle() async {
    final c = widget.controller;
    if (await c.signInWithGoogle()) return true;
    if (!c.googleNeedsCode || !mounted) return false;
    return showGoogleTwoFactorDialog(context, c);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = c.palette;
        final savedCount = c.savedAccounts.length;

        return Dialog(
          backgroundColor: p.dialogSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: p.borderStrong),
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
                                borderRadius: BorderRadius.circular(14),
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
                            Flexible(
                              child: Text(
                                tr('Đăng nhập Spytify', 'Sign in to Spytify'),
                                style: spyDisplayStyle(p, size: 24),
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
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() {
                              _accountMode = 0;
                              _needs2fa = false;
                            }),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _accountMode == 0
                                    ? p.surfaceElevated
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: Text(
                                      tr(
                                        'Tài khoản trên máy',
                                        'Accounts on this device',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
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
                                        fontSize: 13,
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
                            onTap: () => setState(() {
                              _accountMode = 1;
                              _selectedSavedAccount = null;
                              _needs2fa = false;
                            }),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _accountMode == 1
                                    ? p.surfaceElevated
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                tr('Tài khoản khác', 'Other account'),
                                style: TextStyle(
                                  fontSize: 14,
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
                      onPressed: c.googleAuthPending
                          ? null
                          : () async {
                              final ok = await _signInWithGoogle();
                              if (ok && context.mounted) {
                                Navigator.of(context).pop();
                              }
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: p.textPrimary,
                        foregroundColor: p.canvas,
                        shape: const StadiumBorder(),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (c.googleAuthPending) ...[
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                          ] else ...[
                            const Icon(Icons.g_mobiledata_rounded, size: 22),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              c.googleAuthPending
                                  ? tr(
                                      'Đang chờ Google OAuth...',
                                      'Waiting for Google...',
                                    )
                                  : tr(
                                      'Đăng nhập với tài khoản Google',
                                      'Sign in with Google',
                                    ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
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
                          tr('hoặc', 'or'),
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                      ),
                      Expanded(child: Divider(height: 1, color: p.border)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_accountMode == 0) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.background.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: p.border),
                      ),
                      child: c.savedAccounts.isEmpty
                          ? Text(
                              tr(
                                'Chưa có tài khoản nào được lưu trên máy. Đăng nhập bằng Google hoặc tick "Lưu mật khẩu trên thiết bị này" để đăng nhập nhanh lần sau.',
                                'No accounts saved on this device yet. Sign in with Google, or tick "Save password on this device" to sign in faster next time.',
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                color: p.textMuted,
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final acc in c.savedAccounts)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: InkWell(
                                      onTap: () async {
                                        if (acc.provider == 'google') {
                                          final ok = await _signInWithGoogle();
                                          if (ok && context.mounted) {
                                            Navigator.of(context).pop();
                                          }
                                        } else if (acc.savedPassword != null &&
                                            acc.savedPassword!.isNotEmpty) {
                                          final ok = await c.signIn(
                                            email: acc.identifier,
                                            password: acc.savedPassword!,
                                            rememberPassword: true,
                                          );
                                          if (ok && context.mounted) {
                                            Navigator.of(context).pop();
                                          }
                                        } else {
                                          c.statusNotice = null;
                                          _passCtrl.clear();
                                          _login2faCtrl.clear();
                                          setState(() {
                                            _selectedSavedAccount = acc;
                                            _needs2fa = false;
                                          });
                                        }
                                      },
                                      borderRadius: BorderRadius.circular(14),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.surfaceElevated.withValues(
                                            alpha: 0.55,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          border: Border.all(color: p.border),
                                        ),
                                        child: Row(
                                          children: [
                                            _SavedAccountAvatar(
                                              palette: p,
                                              avatarUrl: acc.avatarUrl,
                                              fallbackInitial:
                                                  (acc.displayName.isNotEmpty
                                                          ? acc.displayName
                                                          : acc.identifier)
                                                      .substring(0, 1)
                                                      .toUpperCase(),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    acc.displayName,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: p.textPrimary,
                                                    ),
                                                  ),
                                                  Text(
                                                    acc.email.isNotEmpty
                                                        ? acc.email
                                                        : '@${acc.identifier}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      color: p.textMuted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: p.background,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                border: Border.all(
                                                  color: p.border,
                                                ),
                                              ),
                                              child: Text(
                                                acc.provider == 'google'
                                                    ? 'Google'
                                                    : (acc.savedPassword != null
                                                          ? tr(
                                                              'Đã lưu',
                                                              'Saved',
                                                            )
                                                          : tr(
                                                              'Nhập MK',
                                                              'Password',
                                                            )),
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: p.textSecondary,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            IconButton(
                                              onPressed: () {
                                                if (_selectedSavedAccount
                                                        ?.identifier ==
                                                    acc.identifier) {
                                                  setState(
                                                    () =>
                                                        _selectedSavedAccount =
                                                            null,
                                                  );
                                                }
                                                c.removeSavedAccount(
                                                  acc.identifier,
                                                );
                                              },
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(
                                                minWidth: 24,
                                                minHeight: 24,
                                              ),
                                              icon: Icon(
                                                Icons.close_rounded,
                                                size: 14,
                                                color: p.textMuted,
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
                    if (_selectedSavedAccount != null &&
                        c.savedAccounts.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.background.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.lock_outline_rounded,
                                  size: 14,
                                  color: p.accent,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    tr(
                                      'Nhập mật khẩu · ${_selectedSavedAccount!.displayName}',
                                      'Enter password · ${_selectedSavedAccount!.displayName}',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => setState(() {
                                    _selectedSavedAccount = null;
                                    _needs2fa = false;
                                    c.statusNotice = null;
                                  }),
                                  child: Text(
                                    tr('Đóng', 'Close'),
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _passCtrl,
                              autofocus: true,
                              obscureText: _obscurePassword,
                              onSubmitted: (_) => _submitSavedPassword(),
                              style: TextStyle(
                                fontSize: 14,
                                color: p.textPrimary,
                              ),
                              decoration: InputDecoration(
                                hintText: tr(
                                  'Nhập mật khẩu...',
                                  'Enter password...',
                                ),
                                hintStyle: TextStyle(
                                  fontSize: 14,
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
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: p.border),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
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
                                      tr(
                                        'Lưu mật khẩu trên thiết bị này',
                                        'Save password on this device',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_needs2fa) ...[
                              const SizedBox(height: 8),
                              TextField(
                                controller: _login2faCtrl,
                                keyboardType: TextInputType.number,
                                maxLength: 6,
                                onSubmitted: (_) => _submitSavedPassword(),
                                style: TextStyle(
                                  fontSize: 14,
                                  color: p.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  counterText: '',
                                  hintText: tr(
                                    'Mã 2FA từ Authenticator (6 số)',
                                    'Two-step code from Authenticator (6 digits)',
                                  ),
                                  hintStyle: TextStyle(
                                    fontSize: 14,
                                    color: p.textMuted,
                                  ),
                                  prefixIcon: Icon(
                                    Icons.verified_user_outlined,
                                    size: 16,
                                    color: p.accent,
                                  ),
                                  isDense: true,
                                  filled: true,
                                  fillColor: p.surfaceElevated.withValues(
                                    alpha: 0.45,
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(color: p.accent),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(color: p.accent),
                                  ),
                                ),
                              ),
                            ],
                            if (c.statusNotice != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                c.statusNotice!.contains('REQUIRES_2FA')
                                    ? tr(
                                        'Tài khoản đang bật 2FA. Nhập mã 6 số để tiếp tục.',
                                        'This account uses two-step verification. Enter the 6-digit code to continue.',
                                      )
                                    : c.statusNotice!,
                                style: TextStyle(fontSize: 14, color: p.accent),
                              ),
                            ],
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 38,
                              child: FilledButton(
                                onPressed: c.authLoading
                                    ? null
                                    : _submitSavedPassword,
                                style: FilledButton.styleFrom(
                                  backgroundColor: p.accent,
                                  foregroundColor: p.onAccent,
                                  shape: const StadiumBorder(),
                                ),
                                child: Text(
                                  c.authLoading
                                      ? tr('Đang xử lý...', 'Working...')
                                      : tr('Đăng nhập', 'Sign in'),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                  ],
                  if (_accountMode != 0 || c.savedAccounts.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.background.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(18),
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
                                        tr(
                                          'Khôi phục mật khẩu',
                                          'Recover password',
                                        ),
                                        style: TextStyle(
                                          fontSize: 14,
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
                                        tr(
                                          'Quay lại đăng nhập',
                                          'Back to sign in',
                                        ),
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: p.accent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  tr(
                                    'Nhập email hoặc username để nhận liên kết đặt lại mật khẩu qua hệ thống Spytify.',
                                    'Enter your email or username to get a password reset code from Spytify.',
                                  ),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: p.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _emailCtrl,
                                  onSubmitted: (_) => _sendResetLink(),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: p.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: tr(
                                      'Email hoặc username...',
                                      'Email or username...',
                                    ),
                                    hintStyle: TextStyle(
                                      fontSize: 14,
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
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(color: p.border),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(color: p.accent),
                                    ),
                                  ),
                                ),
                                if (_forgotError != null) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    _forgotError!,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: p.danger,
                                    ),
                                  ),
                                ],
                                if (_resetSent) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: p.success.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: p.success.withValues(
                                          alpha: 0.45,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.check_circle_outline_rounded,
                                          size: 16,
                                          color: p.success,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _use2faReset
                                                ? tr(
                                                    'Tài khoản đã bật 2FA. Nhập mã 6 số từ ứng dụng Authenticator và mật khẩu mới.',
                                                    'This account uses two-step verification. Enter the 6-digit code from your authenticator app and a new password.',
                                                  )
                                                : tr(
                                                    'Đã gửi mã OTP tới "${_emailCtrl.text.trim()}". Nhập mã 6 số và mật khẩu mới bên dưới.',
                                                    'Code sent to "${_emailCtrl.text.trim()}". Enter the 6-digit code and a new password below.',
                                                  ),
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: p.success,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _otpCtrl,
                                    keyboardType: TextInputType.number,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: p.textPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: _use2faReset
                                          ? tr(
                                              'Mã 2FA (6 chữ số)',
                                              'Two-step code (6 digits)',
                                            )
                                          : tr(
                                              'Mã OTP từ email (6 chữ số)',
                                              'Code from the email (6 digits)',
                                            ),
                                      hintStyle: TextStyle(
                                        fontSize: 14,
                                        color: p.textMuted,
                                      ),
                                      prefixIcon: Icon(
                                        Icons.pin_outlined,
                                        size: 16,
                                        color: p.textMuted,
                                      ),
                                      isDense: true,
                                      filled: true,
                                      fillColor: p.surfaceElevated.withValues(
                                        alpha: 0.45,
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: BorderSide(color: p.border),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: BorderSide(color: p.accent),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _newPassCtrl,
                                    obscureText: true,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: p.textPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: tr(
                                        'Mật khẩu mới (tối thiểu 6 ký tự)',
                                        'New password (at least 6 characters)',
                                      ),
                                      hintStyle: TextStyle(
                                        fontSize: 14,
                                        color: p.textMuted,
                                      ),
                                      prefixIcon: Icon(
                                        Icons.lock_outline_rounded,
                                        size: 16,
                                        color: p.textMuted,
                                      ),
                                      isDense: true,
                                      filled: true,
                                      fillColor: p.surfaceElevated.withValues(
                                        alpha: 0.45,
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: BorderSide(color: p.border),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: BorderSide(color: p.accent),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _confirmPassCtrl,
                                    obscureText: true,
                                    onSubmitted: (_) => _submitResetPassword(),
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: p.textPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: tr(
                                        'Xác nhận mật khẩu mới',
                                        'Confirm new password',
                                      ),
                                      hintStyle: TextStyle(
                                        fontSize: 14,
                                        color: p.textMuted,
                                      ),
                                      prefixIcon: Icon(
                                        Icons.lock_reset_rounded,
                                        size: 16,
                                        color: p.textMuted,
                                      ),
                                      isDense: true,
                                      filled: true,
                                      fillColor: p.surfaceElevated.withValues(
                                        alpha: 0.45,
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: BorderSide(color: p.border),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: BorderSide(color: p.accent),
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                SizedBox(
                                  height: 40,
                                  child: FilledButton.icon(
                                    onPressed: _forgotBusy
                                        ? null
                                        : (_resetSent
                                              ? _submitResetPassword
                                              : _sendResetLink),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: p.accent,
                                      foregroundColor: p.onAccent,
                                      shape: const StadiumBorder(),
                                    ),
                                    icon: Icon(
                                      _resetSent
                                          ? Icons.check_rounded
                                          : Icons.send_rounded,
                                      size: 14,
                                    ),
                                    label: Text(
                                      _forgotBusy
                                          ? tr('Đang xử lý...', 'Working...')
                                          : (_resetSent
                                                ? tr(
                                                    'Đặt lại mật khẩu',
                                                    'Reset password',
                                                  )
                                                : tr(
                                                    'Gửi mã OTP khôi phục',
                                                    'Send recovery code',
                                                  )),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                if (_resetSent && !_use2faReset) ...[
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.center,
                                    child: TextButton(
                                      onPressed: _forgotBusy
                                          ? null
                                          : _sendResetLink,
                                      child: Text(
                                        tr('Gửi lại mã OTP', 'Send code again'),
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_resetComplete) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.all(9),
                                    decoration: BoxDecoration(
                                      color: p.success.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: p.success.withValues(
                                          alpha: 0.45,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      tr(
                                        'Đã đặt lại mật khẩu thành công! Vui lòng đăng nhập bằng mật khẩu mới.',
                                        'Password reset! Sign in with your new password.',
                                      ),
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: p.success,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.person_outline_rounded,
                                      size: 14,
                                      color: p.textSecondary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      _isSignUp
                                          ? tr(
                                              'Tạo tài khoản',
                                              'Create account',
                                            )
                                          : tr('Đăng nhập', 'Sign in'),
                                      style: TextStyle(
                                        fontSize: 14,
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
                                        tr(
                                          'Quên mật khẩu?',
                                          'Forgot password?',
                                        ),
                                        style: TextStyle(
                                          fontSize: 13,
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
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: p.textPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: tr(
                                        'Tên hiển thị...',
                                        'Display name...',
                                      ),
                                      hintStyle: TextStyle(
                                        fontSize: 14,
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
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: _signUpOtpCtrl,
                                          keyboardType: TextInputType.number,
                                          maxLength: 6,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: p.textPrimary,
                                          ),
                                          decoration: InputDecoration(
                                            counterText: '',
                                            hintText: tr(
                                              'Mã OTP xác thực email (6 số)',
                                              'Email verification code (6 digits)',
                                            ),
                                            hintStyle: TextStyle(
                                              fontSize: 14,
                                              color: p.textMuted,
                                            ),
                                            prefixIcon: Icon(
                                              Icons.pin_outlined,
                                              size: 16,
                                              color: p.textMuted,
                                            ),
                                            isDense: true,
                                            filled: true,
                                            fillColor: p.surfaceElevated
                                                .withValues(alpha: 0.45),
                                            enabledBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              borderSide: BorderSide(
                                                color: p.border,
                                              ),
                                            ),
                                            focusedBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              borderSide: BorderSide(
                                                color: p.accent,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton(
                                        onPressed: _signUpOtpBusy
                                            ? null
                                            : () async {
                                                final em = _emailCtrl.text
                                                    .trim();
                                                if (!em.contains('@')) {
                                                  c.statusNotice = tr(
                                                    'Vui lòng nhập email hợp lệ để nhận mã OTP.',
                                                    'Enter a valid email to get a code.',
                                                  );
                                                  setState(() {});
                                                  return;
                                                }
                                                setState(
                                                  () => _signUpOtpBusy = true,
                                                );
                                                final ok = await c.sendOtpEmail(
                                                  em,
                                                  createUser: true,
                                                );
                                                if (!mounted) return;
                                                setState(() {
                                                  _signUpOtpBusy = false;
                                                  _signUpOtpSent = ok;
                                                });
                                              },
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: p.accent,
                                          side: BorderSide(
                                            color: p.accent.withValues(
                                              alpha: 0.55,
                                            ),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 11,
                                          ),
                                          shape: const StadiumBorder(),
                                        ),
                                        child: Text(
                                          _signUpOtpBusy
                                              ? tr('Đang gửi...', 'Sending...')
                                              : (_signUpOtpSent
                                                    ? tr(
                                                        'Gửi lại OTP',
                                                        'Resend code',
                                                      )
                                                    : tr(
                                                        'Gửi OTP',
                                                        'Send code',
                                                      )),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                ],
                                TextField(
                                  controller: _emailCtrl,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: p.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: _isSignUp
                                        ? 'Email (vd: ten@gmail.com)...'
                                        : tr(
                                            'Username hoặc email...',
                                            'Username or email...',
                                          ),
                                    hintStyle: TextStyle(
                                      fontSize: 14,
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
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(color: p.border),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(color: p.accent),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _passCtrl,
                                  obscureText: _obscurePassword,
                                  onSubmitted: (_) => _submit(),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: p.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: tr(
                                      'Tối thiểu 6 ký tự',
                                      'At least 6 characters',
                                    ),
                                    hintStyle: TextStyle(
                                      fontSize: 14,
                                      color: p.textMuted,
                                    ),
                                    prefixIcon: Icon(
                                      Icons.lock_outline_rounded,
                                      size: 16,
                                      color: p.textMuted,
                                    ),
                                    suffixIcon: IconButton(
                                      onPressed: () => setState(
                                        () => _obscurePassword =
                                            !_obscurePassword,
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
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(color: p.border),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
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
                                          tr(
                                            'Lưu mật khẩu trên thiết bị này',
                                            'Save password on this device',
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (_needs2fa && !_isSignUp) ...[
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _login2faCtrl,
                                    keyboardType: TextInputType.number,
                                    maxLength: 6,
                                    onSubmitted: (_) => _submit(),
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: p.textPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      counterText: '',
                                      hintText: tr(
                                        'Mã 2FA từ Authenticator (6 số)',
                                        'Two-step code from Authenticator (6 digits)',
                                      ),
                                      hintStyle: TextStyle(
                                        fontSize: 14,
                                        color: p.textMuted,
                                      ),
                                      prefixIcon: Icon(
                                        Icons.verified_user_outlined,
                                        size: 16,
                                        color: p.accent,
                                      ),
                                      isDense: true,
                                      filled: true,
                                      fillColor: p.surfaceElevated.withValues(
                                        alpha: 0.45,
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: BorderSide(color: p.accent),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: BorderSide(color: p.accent),
                                      ),
                                    ),
                                  ),
                                ],
                                if (c.statusNotice != null) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    c.statusNotice!.contains('REQUIRES_2FA')
                                        ? tr(
                                            'Tài khoản đang bật 2FA. Nhập mã 6 số từ ứng dụng Authenticator để tiếp tục.',
                                            'This account uses two-step verification. Enter the 6-digit code from your authenticator app to continue.',
                                          )
                                        : c.statusNotice!,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: p.accent,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                SizedBox(
                                  height: 40,
                                  child: FilledButton(
                                    onPressed: c.authLoading ? null : _submit,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: p.accent,
                                      foregroundColor: p.onAccent,
                                      shape: const StadiumBorder(),
                                    ),
                                    child: Text(
                                      c.authLoading
                                          ? tr('Đang xử lý...', 'Working...')
                                          : (_isSignUp
                                                ? tr(
                                                    'Tạo tài khoản',
                                                    'Create account',
                                                  )
                                                : tr('Đăng nhập', 'Sign in')),
                                      style: const TextStyle(
                                        fontSize: 14,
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
                                            setState(
                                              () => _isSignUp = !_isSignUp,
                                            );
                                          },
                                    child: Text.rich(
                                      TextSpan(
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: p.textMuted,
                                        ),
                                        children: [
                                          TextSpan(
                                            text: _isSignUp
                                                ? tr(
                                                    'Đã có tài khoản? ',
                                                    'Already have an account? ',
                                                  )
                                                : tr(
                                                    'Chưa có tài khoản? ',
                                                    'No account yet? ',
                                                  ),
                                          ),
                                          TextSpan(
                                            text: _isSignUp
                                                ? tr('Đăng nhập', 'Sign in')
                                                : tr(
                                                    'Tạo tài khoản',
                                                    'Create account',
                                                  ),
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              decoration:
                                                  TextDecoration.underline,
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
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textSecondary,
                        side: BorderSide(color: p.border),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.home_outlined, size: 15),
                      label: Text(
                        tr('Quay lại Sóng', 'Back to My Wave'),
                        style: TextStyle(fontSize: 14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () => Win32Bridge.openExternalUrl(
                      'https://www.spytify.stream/terms.html',
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Text(
                        tr('Điều khoản & Chính sách', 'Terms and Privacy'),
                        style: TextStyle(
                          fontSize: 13,
                          decoration: TextDecoration.underline,
                          color: p.textMuted,
                        ),
                      ),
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

class _SavedAccountAvatar extends StatelessWidget {
  const _SavedAccountAvatar({
    required this.palette,
    required this.avatarUrl,
    required this.fallbackInitial,
  });

  final SpyPalette palette;
  final String? avatarUrl;
  final String fallbackInitial;

  @override
  Widget build(BuildContext context) {
    final fallback = CircleAvatar(
      radius: 16,
      backgroundColor: palette.accent.withValues(alpha: 0.2),
      child: Text(
        fallbackInitial,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
          color: palette.accent,
        ),
      ),
    );
    final url = avatarUrl?.trim() ?? '';
    if (url.isEmpty || !(url.startsWith('http://') || url.startsWith('https://'))) {
      return fallback;
    }
    return ClipOval(
      child: Image.network(
        url,
        width: 32,
        height: 32,
        fit: BoxFit.cover,
        cacheWidth: 96,
        cacheHeight: 96,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
