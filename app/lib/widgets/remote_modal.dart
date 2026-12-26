import 'dart:async';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/screens/remote_screen.dart';
import 'package:spytify_ferrum/services/remote/remote_host.dart';
import 'package:spytify_ferrum/services/remote/remote_wire.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Trên điện thoại mở màn hình điều khiển, trên máy tính mở hộp thoại ghép đôi.
Future<void> showRemoteModal(
  BuildContext context,
  FerrumController controller,
) {
  if (Platform.isIOS || Platform.isAndroid) {
    return showRemoteScreen(context, controller);
  }
  return showDialog<void>(
    context: context,
    builder: (_) => _RemoteDialog(controller: controller),
  );
}

class _RemoteDialog extends StatefulWidget {
  const _RemoteDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_RemoteDialog> createState() => _RemoteDialogState();
}

class _RemoteDialogState extends State<_RemoteDialog> {
  late final RemoteHost _host = widget.controller.remoteHost;
  bool _busy = false;
  bool _failed = false;

  /// Tường lửa Windows đang chặn điện thoại.
  bool _blocked = false;
  bool _allowing = false;
  bool _refused = false;

  @override
  void initState() {
    super.initState();
    if (_host.running) unawaited(_checkFirewall());
    // Chưa có điện thoại nào thì việc duy nhất cần làm ở đây là ghép đôi.
    if (_host.running && _host.devices.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _host.beginPairing();
      });
    }
  }

  @override
  void dispose() {
    // Mã chỉ có hiệu lực khi đang hiện trên màn hình.
    scheduleMicrotask(_host.cancelPairing);
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await _host.start();
      unawaited(_checkFirewall());
      if (mounted && _host.devices.isEmpty) _host.beginPairing();
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _checkFirewall() async {
    final allowed = await Win32Bridge.isRemoteAllowed();
    if (mounted) setState(() => _blocked = !allowed);
  }

  Future<void> _allow() async {
    setState(() {
      _allowing = true;
      _refused = false;
    });
    final allowed = await Win32Bridge.allowRemote();
    if (!mounted) return;
    setState(() {
      _allowing = false;
      _blocked = !allowed;
      _refused = !allowed;
    });
  }

  Future<void> _stop() async {
    await _host.stop();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, _host]),
      builder: (context, _) {
        final p = widget.controller.palette;
        final running = _host.running;
        final code = _host.pairingCode;
        return SpyDialog(
          palette: p,
          title: tr('Chế độ Remote', 'Remote'),
          subtitle: !running
              ? tr(
                  'Dùng app Spytify trên điện thoại để điều khiển nhạc đang '
                      'phát trên máy tính. Hai máy cần chung mạng Wi-Fi.',
                  'Use the Spytify app on your phone to control the music '
                      'playing on this computer. Both need the same Wi-Fi.',
                )
              : code != null
              ? tr(
                  'Trên điện thoại, mở Spytify, bấm nút Remote, chọn máy '
                      '"${_host.name}" rồi nhập mã này.',
                  'On your phone, open Spytify, tap Remote, choose '
                      '"${_host.name}" and enter this code.',
                )
              : tr(
                  'Điện thoại đã ghép đôi sẽ tự kết nối khi mở Remote.',
                  'Paired phones connect by themselves when they open Remote.',
                ),
          body: running
              ? _buildRunning(p, code)
              : _failed
              ? Text(
                  tr(
                    'Chưa bật được Remote. Hãy kiểm tra mạng rồi thử lại.',
                    'Could not turn Remote on. Check the network and retry.',
                  ),
                  style: TextStyle(fontSize: 15, color: p.danger),
                )
              : null,
          actions: running
              ? [
                  SpyPillButton(
                    palette: p,
                    label: tr('Tắt Remote', 'Turn off'),
                    height: 44,
                    onTap: _stop,
                  ),
                  SpyPillButton(
                    palette: p,
                    label: code != null
                        ? tr('Đổi mã', 'New code')
                        : tr('Ghép điện thoại', 'Pair a phone'),
                    primary: code == null,
                    height: 44,
                    onTap: _host.beginPairing,
                  ),
                ]
              : [
                  SpyPillButton(
                    palette: p,
                    label: tr('Bật Remote', 'Turn on Remote'),
                    primary: true,
                    busy: _busy,
                    height: 44,
                    onTap: _start,
                  ),
                ],
        );
      },
    );
  }

  Widget _buildRunning(SpyPalette p, String? code) {
    final note = TextStyle(fontSize: 14, height: 1.45, color: p.textSecondary);
    final address = _host.addresses.firstOrNull;
    final port = _host.boundPort == kRemotePort ? '' : ':${_host.boundPort}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_blocked) ...[
          Text(
            _refused
                ? tr(
                    'Windows chưa cho phép. Bấm lại rồi chọn Yes khi Windows '
                        'hỏi, có thể cần mật khẩu quản trị.',
                    'Windows did not allow it. Try again and choose Yes when '
                        'Windows asks. It may need an administrator password.',
                  )
                : tr(
                    'Tường lửa Windows đang chặn điện thoại kết nối vào '
                        'Spytify.',
                    'Windows Firewall is blocking phones from reaching '
                        'Spytify.',
                  ),
            style: note.copyWith(color: p.danger),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: SpyPillButton(
              palette: p,
              label: tr('Cho phép kết nối', 'Allow connections'),
              primary: true,
              busy: _allowing,
              height: 44,
              onTap: _allow,
            ),
          ),
          const SizedBox(height: 20),
        ],
        if (code != null) ...[
          SpyFieldLabel(palette: p, label: tr('Mã ghép đôi', 'Pairing code')),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SelectableText(
              formatRemoteCode(code),
              style: TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              tr(
                'Mã dùng một lần, hết hạn sau 5 phút.',
                'Works once and expires after 5 minutes.',
              ),
              if (address != null)
                tr(
                  'Nếu điện thoại không thấy máy này, nhập địa chỉ '
                      '$address$port.',
                  'If the phone cannot find this computer, enter '
                      '$address$port.',
                ),
            ].join(' '),
            style: note,
          ),
        ] else if (_host.pairingLocked)
          Text(
            tr(
              'Mã bị nhập sai quá nhiều lần nên đã hủy. Bấm Ghép điện thoại '
                  'để lấy mã mới.',
              'Too many wrong attempts, so the code was cancelled. Choose '
                  'Pair a phone for a new one.',
            ),
            style: note.copyWith(color: p.danger),
          ),
        if (_host.devices.isNotEmpty) ...[
          if (code != null || _host.pairingLocked) const SizedBox(height: 20),
          SpyFieldLabel(
            palette: p,
            label: tr('Điện thoại đã ghép', 'Paired phones'),
          ),
          for (final d in _host.devices)
            Row(
              children: [
                Icon(
                  Icons.smartphone_rounded,
                  size: 22,
                  color: d.connected ? p.success : p.textMuted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: p.textPrimary),
                      ),
                      Text(
                        d.connected
                            ? tr('Đang kết nối', 'Connected')
                            : tr('Không kết nối', 'Not connected'),
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _host.forget(d.id),
                  style: TextButton.styleFrom(
                    foregroundColor: p.danger,
                    minimumSize: const Size(44, 48),
                  ),
                  child: Text(tr('Gỡ', 'Remove')),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
