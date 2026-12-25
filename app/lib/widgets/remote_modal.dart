import 'package:flutter/services.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';

Future<void> showRemoteModal(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _RemoteDialog(controller: controller),
);

class _RemoteDialog extends StatelessWidget {
  const _RemoteDialog({required this.controller});

  final FerrumController controller;

  Future<void> _copyLink(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: controller.remoteUrl));
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Đã sao chép link điều khiển.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _start(BuildContext context) async {
    await controller.startRemoteServer();
    if (context.mounted && controller.remoteRunning) await _copyLink(context);
  }

  Future<void> _stop(BuildContext context) async {
    await controller.stopRemoteServer();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final p = c.palette;
        final running = c.remoteRunning;
        return SpyDialog(
          palette: p,
          title: 'Chế độ Remote',
          subtitle: running
              ? 'Mở link này trên điện thoại cùng mạng Wi-Fi, rồi nhập mã.'
              : 'Dùng điện thoại điều khiển nhạc đang phát trên máy tính. Hai '
                    'máy cần chung mạng Wi-Fi.',
          body: running
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      c.remoteUrl,
                      style: TextStyle(fontSize: 17, color: p.textPrimary),
                    ),
                    const SizedBox(height: 18),
                    SpyFieldLabel(palette: p, label: 'Mã ghép nối'),
                    SelectableText(
                      c.remotePairingCode,
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                )
              : null,
          actions: running
              ? [
                  SpyPillButton(
                    palette: p,
                    label: 'Ngắt kết nối',
                    height: 44,
                    onTap: () => _stop(context),
                  ),
                  SpyPillButton(
                    palette: p,
                    label: 'Đổi mã',
                    height: 44,
                    onTap: c.regenerateRemoteCode,
                  ),
                  SpyPillButton(
                    palette: p,
                    label: 'Sao chép link',
                    primary: true,
                    height: 44,
                    onTap: () => _copyLink(context),
                  ),
                ]
              : [
                  SpyPillButton(
                    palette: p,
                    label: 'Bật Remote',
                    primary: true,
                    height: 44,
                    onTap: () => _start(context),
                  ),
                ],
        );
      },
    );
  }
}
