import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Thẻ chọn một trong vài lựa chọn, thẻ đang chọn được tô kín.
class SpyOptionCard extends StatelessWidget {
  const SpyOptionCard({
    super.key,
    required this.palette,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.icon,
  });

  final SpyPalette palette;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final ink = selected ? p.canvas : p.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? p.textPrimary : p.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 28, color: ink),
                  const SizedBox(height: 12),
                ],
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: selected
                          ? p.canvas.withValues(alpha: 0.72)
                          : p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hai lựa chọn cạnh nhau, cao bằng nhau.
class SpyOptionPair extends StatelessWidget {
  const SpyOptionPair({super.key, required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: left),
        const SizedBox(width: 12),
        Expanded(child: right),
      ],
    ),
  );
}

/// Dòng bật tắt có giải thích ngắn.
class SpySwitchRow extends StatelessWidget {
  const SpySwitchRow({
    super.key,
    required this.palette,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final SpyPalette palette;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return MergeSemantics(
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Switch(
                value: value,
                activeTrackColor: p.accent,
                activeThumbColor: p.onAccent,
                inactiveTrackColor: p.surfaceElevated,
                inactiveThumbColor: p.textSecondary,
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dòng báo lỗi trong hộp thoại.
class SpyDialogError extends StatelessWidget {
  const SpyDialogError({
    super.key,
    required this.palette,
    required this.message,
  });

  final SpyPalette palette;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(fontSize: 15, height: 1.4, color: palette.danger),
      ),
    ),
  );
}
