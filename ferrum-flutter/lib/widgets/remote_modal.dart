import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/hover_impact.dart';

Future<void> showRemoteModal(
  BuildContext context,
  FerrumController controller,
) async {
  var closing = false;
  void safePop(BuildContext dialogCtx) {
    if (closing) return;
    closing = true;
    final nav = Navigator.of(dialogCtx, rootNavigator: true);
    if (nav.canPop()) {
      nav.pop();
    }
  }

  await showDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'remote_modal_dismiss',
    barrierColor: Colors.black.withValues(alpha: 0.68),
    builder: (ctx) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final p = controller.palette;
        final isOnline = controller.remoteRunning;
        final cardBg = p.isLight ? p.dialogSurface : const Color(0xFF111114);
        final innerCardBg = p.isLight
            ? p.surfaceElevated.withValues(alpha: 0.5)
            : const Color(0xFF16161A);
        final noteBg = p.isLight
            ? p.surfaceElevated.withValues(alpha: 0.35)
            : const Color(0xFF151519);

        return Center(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Dialog(
              backgroundColor: cardBg,
              surfaceTintColor: Colors.transparent,
              elevation: 24,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 24,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: p.borderStrong),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Chế độ Remote',
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.2,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Điều khiển phát nhạc từ xa trên máy tính',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => safePop(ctx),
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              minimumSize: const Size(30, 30),
                              padding: EdgeInsets.zero,
                            ),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      Divider(height: 28, thickness: 1, color: p.border),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        decoration: BoxDecoration(
                          color: innerCardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: isOnline ? p.success : p.textMuted,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: 'Spytify Desktop ',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        TextSpan(
                                          text: isOnline
                                              ? '· Đang chạy LAN'
                                              : '· Đang tắt',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: isOnline
                                                ? p.success
                                                : p.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  SelectableText(
                                    isOnline
                                        ? controller.remoteUrl
                                        : 'Phát nhạc trên máy tính và cho phép điện thoại điều khiển từ xa',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isOnline) ...[
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: p.background,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: p.border),
                                ),
                                child: SelectableText(
                                  controller.remotePairingCode,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.0,
                                    color: p.accent,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (!isOnline)
                        SpyHoverImpact(
                          scale: 1.015,
                          glowColor: p.isLight
                              ? const Color(0xFF111827)
                              : Colors.white,
                          glowAlpha: 0.14,
                          glowBlur: 16,
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: double.infinity,
                            height: 44,
                            child: FilledButton(
                              onPressed: () async {
                                await controller.startRemoteServer();
                                await Clipboard.setData(
                                  ClipboardData(text: controller.remoteUrl),
                                );
                                if (!context.mounted) return;
                                ScaffoldMessenger.maybeOf(context)
                                    ?.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Đã bật & sao chép link LAN Remote: ${controller.remoteUrl}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    duration: const Duration(seconds: 2),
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
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Bật chế độ Remote',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 42,
                                child: FilledButton(
                                  onPressed: () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: controller.remoteUrl),
                                    );
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.maybeOf(context)
                                        ?.showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Đã sao chép link LAN Remote: ${controller.remoteUrl}',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                        duration: const Duration(seconds: 2),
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
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  child: const Text(
                                    'Mở & sao chép link Remote',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              height: 42,
                              child: OutlinedButton(
                                onPressed: controller.regenerateRemoteCode,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.textPrimary,
                                  side: BorderSide(color: p.borderStrong),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text(
                                  'Đổi mã',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: noteBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Text(
                          'Chế độ Remote dùng để điều khiển phát nhạc trên máy tính từ xa. Trên điện thoại, bạn nghe nhạc trực tiếp qua Bot Spy Jam trong phòng thoại (/p, /pa).',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.48,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                      Divider(height: 28, thickness: 1, color: p.border),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Tự động đồng bộ bài hát và tiến độ giây',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ),
                          if (isOnline)
                            TextButton(
                              onPressed: () async {
                                await controller.stopRemoteServer();
                                if (ctx.mounted) safePop(ctx);
                              },
                              child: Text(
                                'Ngắt kết nối',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.danger,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
