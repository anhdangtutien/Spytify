import 'dart:io';

import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Báo có bản mới, phủ lên cả app. Khi bản đang dùng đã ngừng hỗ trợ thì không
/// đóng được, chỉ còn cách cập nhật.
class UpdatePrompt extends StatelessWidget {
  const UpdatePrompt({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final update = c.updateInfo!;
    final required = c.updateRequired;
    final canInstall = Platform.isWindows && update.installerUrl != null;
    final notes = update.notes.trim();
    final error = c.updateError;
    return Stack(
      fit: StackFit.expand,
      children: [
        ModalBarrier(
          color: Colors.black.withValues(alpha: required ? 0.82 : 0.6),
          dismissible: false,
        ),
        SpyDialog(
          palette: p,
          title: required ? 'Cần cập nhật Spytify' : 'Có bản Spytify mới',
          subtitle: required
              ? 'Bản bạn đang dùng đã ngừng hỗ trợ. Cập nhật để nghe tiếp.'
              : 'Nhạc, bài yêu thích và cài đặt được giữ nguyên.',
          onClose: required || c.updateInstalling ? null : c.dismissUpdate,
          dismissible: !required && !c.updateInstalling,
          body: notes.isEmpty && error == null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          error,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    if (notes.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: SingleChildScrollView(
                          child: Text(
                            notes,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
          actions: [
            if (!required)
              SpyPillButton(
                palette: p,
                label: 'Để sau',
                onTap: c.updateInstalling ? null : c.dismissUpdate,
              ),
            if (!canInstall || error != null)
              SpyPillButton(
                palette: p,
                label: 'Mở trang tải',
                primary: !canInstall,
                onTap: () => Win32Bridge.openExternalUrl(update.releaseUrl),
              ),
            if (canInstall)
              SpyPillButton(
                palette: p,
                label: c.updateInstalling ? 'Đang tải' : 'Cập nhật ngay',
                primary: true,
                busy: c.updateInstalling,
                onTap: c.installUpdate,
              ),
          ],
        ),
      ],
    );
  }
}
