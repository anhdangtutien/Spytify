import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/vesper_icons.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Bảng chọn 20 icon Vesper (10 Điệp viên + 10 Casual) nổi ngay trên ô chat.
class VesperIconPicker extends StatefulWidget {
  const VesperIconPicker({
    super.key,
    required this.palette,
    required this.isPremium,
    required this.onPick,
    this.onLockedTap,
    this.compact = false,
  });

  final SpyPalette palette;
  final bool isPremium;
  final ValueChanged<VesperIcon> onPick;
  final VoidCallback? onLockedTap;
  final bool compact;

  @override
  State<VesperIconPicker> createState() => _VesperIconPickerState();
}

class _VesperIconPickerState extends State<VesperIconPicker> {
  bool _showLockedHint = false;

  void _tapLocked() {
    setState(() => _showLockedHint = true);
    widget.onLockedTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: widget.compact ? double.infinity : 356,
          maxHeight: widget.compact ? 360 : 400,
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(
            color: p.dialogSurface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.borderStrong),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isLight ? 0.14 : 0.45),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionHeader(
                  palette: p,
                  title: tr('Điệp viên', 'Spy'),
                ),
                const SizedBox(height: 8),
                _IconGrid(
                  palette: p,
                  icons: kVesperSpyIcons,
                  locked: false,
                  onPick: widget.onPick,
                  onLockedTap: _tapLocked,
                ),
                const SizedBox(height: 12),
                _SectionHeader(
                  palette: p,
                  title: 'Casual',
                  locked: !widget.isPremium,
                  lockedNote: _showLockedHint
                      ? tr(
                          'Cần gói Premium để dùng bộ này',
                          'Premium required for this pack',
                        )
                      : tr('Dành cho Premium', 'Premium only'),
                ),
                const SizedBox(height: 8),
                _IconGrid(
                  palette: p,
                  icons: kVesperCasualIcons,
                  locked: !widget.isPremium,
                  onPick: widget.onPick,
                  onLockedTap: _tapLocked,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.palette,
    required this.title,
    this.locked = false,
    this.lockedNote,
  });

  final SpyPalette palette;
  final String title;
  final bool locked;
  final String? lockedNote;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          if (locked) ...[
            const SizedBox(width: 8),
            Icon(Icons.lock_rounded, size: 14, color: p.textMuted),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                lockedNote ?? tr('Dành cho Premium', 'Premium only'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: p.textMuted,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _IconGrid extends StatelessWidget {
  const _IconGrid({
    required this.palette,
    required this.icons,
    required this.locked,
    required this.onPick,
    required this.onLockedTap,
  });

  final SpyPalette palette;
  final List<VesperIcon> icons;
  final bool locked;
  final ValueChanged<VesperIcon> onPick;
  final VoidCallback onLockedTap;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: icons.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 5,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 1,
      ),
      itemBuilder: (context, index) {
        final icon = icons[index];
        return _IconCell(
          palette: palette,
          icon: icon,
          locked: locked,
          onTap: locked ? onLockedTap : () => onPick(icon),
        );
      },
    );
  }
}

class _IconCell extends StatelessWidget {
  const _IconCell({
    required this.palette,
    required this.icon,
    required this.locked,
    required this.onTap,
  });

  final SpyPalette palette;
  final VesperIcon icon;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final semantic = locked
        ? tr(
            '${icon.label}, dành cho Premium, đang khóa',
            '${icon.label}, Premium only, locked',
          )
        : icon.label;
    return Semantics(
      button: true,
      enabled: !locked,
      label: semantic,
      child: Tooltip(
        message: locked
            ? tr('${icon.label} (Premium)', '${icon.label} (Premium)')
            : icon.label,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            hoverColor: p.textPrimary.withValues(alpha: locked ? 0.04 : 0.1),
            splashColor: p.accent.withValues(alpha: locked ? 0.04 : 0.18),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Opacity(
                opacity: locked ? 0.34 : 1.0,
                child: Image.asset(
                  icon.asset,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hiển thị 1–3 icon Vesper lớn như sticker khi tin nhắn không có chữ đi kèm.
class VesperStickerRow extends StatelessWidget {
  const VesperStickerRow({
    super.key,
    required this.icons,
  });

  final List<VesperIcon> icons;

  @override
  Widget build(BuildContext context) {
    final size = icons.length == 1 ? 108.0 : 88.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final icon in icons)
            Semantics(
              image: true,
              label: icon.label,
              child: Tooltip(
                message: icon.label,
                child: Image.asset(
                  icon.asset,
                  width: size,
                  height: size,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
