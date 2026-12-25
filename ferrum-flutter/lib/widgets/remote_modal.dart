import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/remote_screen.dart';
import 'package:spytify_ferrum/services/remote/remote_host.dart';
import 'package:spytify_ferrum/services/remote/remote_wire.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';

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

  String _tr(String vi, String en) =>
      widget.controller.locale == 'en' ? en : vi;

  @override
  void initState() {
    super.initState();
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
      if (mounted && _host.devices.isEmpty) _host.beginPairing();
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _busy = false);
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
          title: _tr('Chế độ Remote', 'Remote'),
          subtitle: !running
              ? _tr(
                  'Dùng app Spytify trên điện thoại để điều khiển nhạc đang '
                      'phát trên máy tính. Hai máy cần chung mạng Wi-Fi.',
                  'Use the Spytify app on your phone to control the music '
                      'playing on this computer. Both need the same Wi-Fi.',
                )
              : code != null
              ? _tr(
                  'Trên điện thoại, mở Spytify, bấm nút Remote, chọn máy '
                      '"${_host.name}" rồi nhập mã này.',
                  'On your phone, open Spytify, tap Remote, choose '
                      '"${_host.name}" and enter this code.',
                )
              : _tr(
                  'Điện thoại đã ghép đôi sẽ tự kết nối khi mở Remote.',
                  'Paired phones connect by themselves when they open Remote.',
                ),
          body: running
              ? _buildRunning(p, code)
              : _failed
              ? Text(
                  _tr(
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
                    label: _tr('Tắt Remote', 'Turn off'),
                    height: 44,
                    onTap: _stop,
                  ),
                  SpyPillButton(
                    palette: p,
                    label: code != null
                        ? _tr('Đổi mã', 'New code')
                        : _tr('Ghép điện thoại', 'Pair a phone'),
                    primary: code == null,
                    height: 44,
                    onTap: _host.beginPairing,
                  ),
                ]
              : [
                  SpyPillButton(
                    palette: p,
                    label: _tr('Bật Remote', 'Turn on Remote'),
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
        if (code != null) ...[
          SpyFieldLabel(palette: p, label: _tr('Mã ghép đôi', 'Pairing code')),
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
              _tr(
                'Mã dùng một lần, hết hạn sau 5 phút.',
                'Works once and expires after 5 minutes.',
              ),
              if (address != null)
                _tr(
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
            _tr(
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
            label: _tr('Điện thoại đã ghép', 'Paired phones'),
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
                            ? _tr('Đang kết nối', 'Connected')
                            : _tr('Không kết nối', 'Not connected'),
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
                  child: Text(_tr('Gỡ', 'Remove')),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
