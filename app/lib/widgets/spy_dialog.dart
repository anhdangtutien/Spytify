import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Khung hộp thoại dùng chung: tiêu đề lớn, nút đóng, nội dung cuộn được và
/// hàng nút ở cuối.
class SpyDialog extends StatelessWidget {
  const SpyDialog({
    super.key,
    required this.palette,
    required this.title,
    this.subtitle,
    this.leading,
    this.body,
    this.actions = const [],
    this.width = 460,
    this.scrollable = true,
    this.dismissible = true,
    this.onClose,
  });

  final SpyPalette palette;
  final String title;
  final String? subtitle;

  /// Hình nhỏ đứng trước tiêu đề, ví dụ ảnh bìa bài hát.
  final Widget? leading;
  final Widget? body;
  final List<Widget> actions;
  final double width;

  /// Tắt khi [body] tự cuộn, ví dụ một danh sách dài.
  final bool scrollable;

  /// Tạm khóa nút đóng và cú kéo xuống trong lúc đang lưu hoặc gửi.
  final bool dismissible;

  /// Việc làm khi bấm đóng, cho hộp thoại không nằm trên một route riêng.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final content = body == null
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: body,
          );
    void safeClose() {
      if (onClose != null) {
        onClose!();
        return;
      }
      final nav = Navigator.of(context);
      if (nav.canPop()) nav.pop();
    }

    final bodyTree = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 12, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (leading != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: leading,
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: spyDisplayStyle(p, size: 26),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            subtitle!,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.45,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Đóng', 'Close'),
                  onPressed: dismissible ? safeClose : null,
                  color: p.textSecondary,
                  iconSize: 22,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          if (content != null)
            Flexible(
              child: scrollable
                  ? SingleChildScrollView(child: content)
                  : content,
            ),
          if (actions.isEmpty)
            const SizedBox(height: 24)
          else
            Padding(
              padding: const EdgeInsets.all(24),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 10,
                children: actions,
              ),
            ),
        ],
      ),
    );

    if (p.isLiquidGlass) {
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        swipeToClose: dismissible,
        child: SpyGlass(
          palette: p,
          radius: 28,
          rim: 6,
          child: Material(type: MaterialType.transparency, child: bodyTree),
        ),
      );
    }

    return Dialog(
      backgroundColor: p.dialogSurface,
      insetPadding: const EdgeInsets.all(16),
      swipeToClose: dismissible,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.border),
      ),
      child: bodyTree,
    );
  }
}

/// Hỏi lại trước một việc không hoàn tác được. Trả về `true` khi đồng ý.
Future<bool> showSpyConfirm(
  BuildContext context, {
  required SpyPalette palette,
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => SpyDialog(
      palette: palette,
      title: title,
      subtitle: message,
      actions: [
        SpyPillButton(
          palette: palette,
          label: tr('Hủy', 'Cancel'),
          height: 44,
          onTap: () {
            final nav = Navigator.of(ctx);
            if (nav.canPop()) nav.pop(false);
          },
        ),
        SpyPillButton(
          palette: palette,
          label: confirmLabel,
          danger: true,
          height: 44,
          onTap: () {
            final nav = Navigator.of(ctx);
            if (nav.canPop()) nav.pop(true);
          },
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Kiểu ô nhập dùng chung, nền trung tính và bo tròn theo nút viên thuốc.
InputDecoration spyFieldDecoration(
  SpyPalette p, {
  String? hint,
  Widget? prefix,
  Widget? suffix,
}) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: color, width: width),
      );
  final liquid = p.isLiquidGlass;
  final idleBorder = liquid
      ? (p.isLight ? const Color(0x2E000000) : const Color(0x52FFFFFF))
      : Colors.transparent;
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(fontSize: 15, color: p.textMuted),
    isDense: true,
    filled: true,
    fillColor: liquid
        ? (p.isLight ? const Color(0x9EFFFFFF) : const Color(0x4A181F33))
        : p.surfaceElevated,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    prefixIcon: prefix,
    suffixIcon: suffix,
    counterText: '',
    border: border(idleBorder),
    enabledBorder: border(idleBorder),
    disabledBorder: border(idleBorder),
    focusedBorder: border(p.accent, 1.5),
  );
}

/// Ô nhập có nhãn phía trên.
class SpyField extends StatelessWidget {
  const SpyField({
    super.key,
    required this.palette,
    required this.controller,
    this.label,
    this.hint,
    this.autofocus = false,
    this.obscure = false,
    this.enabled = true,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    this.suffix,
    this.onChanged,
    this.onSubmitted,
  });

  final SpyPalette palette;
  final TextEditingController controller;
  final String? label;
  final String? hint;
  final bool autofocus;
  final bool obscure;
  final bool enabled;
  final int maxLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final field = TextField(
      controller: controller,
      autofocus: autofocus,
      obscureText: obscure,
      enabled: enabled,
      maxLines: maxLines,
      maxLength: maxLength,
      keyboardType: keyboardType,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: TextStyle(fontSize: 15, color: p.textPrimary),
      decoration: spyFieldDecoration(p, hint: hint, suffix: suffix),
    );
    if (label == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SpyFieldLabel(palette: p, label: label!),
        field,
      ],
    );
  }
}

class SpyFieldLabel extends StatelessWidget {
  const SpyFieldLabel({super.key, required this.palette, required this.label});

  final SpyPalette palette;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: palette.textPrimary,
      ),
    ),
  );
}
