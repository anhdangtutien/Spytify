import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Nút viên thuốc: bản chính mang màu nhấn, bản phụ dùng nền trung tính.
class SpyPillButton extends StatelessWidget {
  const SpyPillButton({
    super.key,
    required this.palette,
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.danger = false,
    this.busy = false,
    this.height = 48,
  });

  final SpyPalette palette;
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool primary;

  /// Việc không hoàn tác được, như xóa.
  final bool danger;

  /// Đang tải: thay biểu tượng bằng vòng xoay và tạm khóa nút.
  final bool busy;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final onDanger =
        ThemeData.estimateBrightnessForColor(p.danger) == Brightness.light
        ? Colors.black
        : Colors.white;
    final foreground = danger
        ? onDanger
        : primary
        ? p.onAccent
        : p.textPrimary;
    final background = danger
        ? p.danger
        : primary
        ? p.accent
        : p.surfaceElevated;
    // Đang tải thì giữ nguyên màu, chỉ mờ đi khi chưa bấm được.
    final idle = busy ? 1.0 : 0.45;
    final enabled = !busy && onTap != null;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: foreground,
            ),
          )
        else if (icon != null)
          Icon(
            icon,
            size: 24,
            color: enabled ? foreground : foreground.withValues(alpha: idle),
          ),
        if (busy || icon != null) const SizedBox(width: 10),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: kSpyTextFont,
              fontSize: height >= 54 ? 18 : 16,
              fontWeight: FontWeight.w700,
              color: enabled ? foreground : foreground.withValues(alpha: idle),
            ),
          ),
        ),
      ],
    );

    if (p.isLiquidGlass) {
      return Semantics(
        button: true,
        enabled: enabled,
        child: SpyGlassPill(
          palette: p,
          tint: danger ? p.danger : (primary ? p.accent : null),
          radius: height / 2,
          opacity: enabled ? 1.0 : idle,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: busy ? null : onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: height * 0.46),
                  child: Center(widthFactor: 1.0, child: content),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return FilledButton(
      onPressed: busy ? null : onTap,
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        disabledBackgroundColor: background.withValues(alpha: idle),
        disabledForegroundColor: foreground.withValues(alpha: idle),
        minimumSize: Size(0, height),
        padding: EdgeInsets.symmetric(horizontal: height * 0.46),
        shape: const StadiumBorder(),
        textStyle: TextStyle(
          fontFamily: kSpyTextFont,
          fontSize: height >= 54 ? 18 : 16,
          fontWeight: FontWeight.w700,
        ),
      ),
      child: content,
    );
  }
}

/// Một lựa chọn trong dãy viên thuốc, mục đang chọn đảo màu nền.
class SpyChoicePill extends StatelessWidget {
  const SpyChoicePill({
    super.key,
    required this.palette,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailing,
    this.leading,
  });

  final SpyPalette palette;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? trailing;
  final IconData? leading;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final foreground = selected && !p.isLiquidGlass ? p.canvas : p.textPrimary;
    final inner = InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[
                Icon(leading, size: 18, color: foreground),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 2),
                Icon(trailing, size: 20, color: foreground),
              ],
            ],
          ),
        ),
      ),
    );
    if (p.isLiquidGlass && selected) {
      return Semantics(
        button: true,
        selected: true,
        child: SpyGlassSelection(
          radius: 22,
          child: Material(
            type: MaterialType.transparency,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: inner,
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? p.textPrimary : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: inner,
      ),
    );
  }
}

/// Ảnh bìa của bài hát, nghệ sĩ hoặc mix, có hình thay thế khi chưa có bìa.
class SpyArt extends StatelessWidget {
  const SpyArt({
    super.key,
    required this.palette,
    required this.url,
    this.label,
    this.radius = 14,
  });

  final SpyPalette palette;
  final String? url;

  /// Tên dùng để tìm ảnh mẫu khi không có [url].
  final String? label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final source = url?.trim() ?? '';
    final remote =
        source.startsWith('http://') || source.startsWith('https://');
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SpyCoverImage(
        url: remote ? source : null,
        filePath: remote || source.isEmpty ? null : source,
        assetPath: refArtFor(label),
        fallback: ColoredBox(
          color: palette.surfaceElevated,
          child: Center(
            child: Icon(Icons.music_note_rounded, color: palette.textMuted),
          ),
        ),
      ),
    );
  }
}

/// Dãy lựa chọn ngắn, chỉ một mục được chọn.
class SpySegments<T> extends StatelessWidget {
  const SpySegments({
    super.key,
    required this.palette,
    required this.options,
    required this.value,
    required this.onChanged,
    this.semanticsLabel,
  });

  final SpyPalette palette;
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String Function(T, String)? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        children: [
          for (final (id, label) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: id == value,
                label: semanticsLabel?.call(id, label),
                excludeSemantics: semanticsLabel != null,
                child: Material(
                  color: id == value ? p.textPrimary : Colors.transparent,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(id),
                    child: SizedBox(
                      height: 44,
                      child: Center(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: id == value ? p.canvas : p.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
