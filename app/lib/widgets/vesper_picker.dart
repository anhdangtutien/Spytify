import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_effort.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/side_panel.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/vesper_quota.dart';

String vesperAvatarAsset(VesperOutfit outfit) => switch (outfit) {
  VesperOutfit.casual => 'assets/vesper/avatar_casual.webp',
  VesperOutfit.spy => 'assets/vesper/avatar_spy.webp',
};

String vesperEffortLabel(VesperEffort effort) => switch (effort) {
  VesperEffort.low => 'Low',
  VesperEffort.medium => 'Medium',
  VesperEffort.high => 'High',
};

String vesperEffortDescription(VesperEffort effort) => switch (effort) {
  VesperEffort.low => tr('1–2 câu, ít token nhất', '1–2 sentences, fewest tokens'),
  VesperEffort.medium => tr('3–4 câu, vừa đủ ý', '3–4 sentences, balanced'),
  VesperEffort.high => tr(
    '5–6 câu trở lên, tốn token nhất',
    '5–6+ sentences, most tokens',
  ),
};

class _CharacterInfo {
  const _CharacterInfo({
    required this.id,
    required this.name,
    required this.roleVi,
    required this.roleEn,
    this.letterColor,
    this.unlocked = false,
  });

  final String id;
  final String name;
  final String roleVi;
  final String roleEn;
  final Color? letterColor;
  final bool unlocked;

  String get role => tr(roleVi, roleEn);
}

/// Danh sách nhân vật đặt ở một chỗ để khi ra mắt nhân vật mới chỉ cần mở khóa.
const List<_CharacterInfo> _kCharacters = [
  _CharacterInfo(
    id: 'vesper',
    name: 'Vesper-07',
    roleVi: 'Điệp viên săn nhạc, tinh nghịch',
    roleEn: 'Playful music spy',
    unlocked: true,
  ),
  _CharacterInfo(
    id: 'silver',
    name: 'Silver',
    roleVi: 'DJ đêm, hay ngủ gật',
    roleEn: 'Sleepy night DJ',
    letterColor: Color(0xFF8FDDF0),
  ),
  _CharacterInfo(
    id: 'shade',
    name: 'Shade',
    roleVi: 'Thám tử lạnh lùng',
    roleEn: 'Deadpan detective',
    letterColor: Color(0xFFAF95FF),
  ),
  _CharacterInfo(
    id: 'echo',
    name: 'Echo',
    roleVi: 'Vũ công đường phố',
    roleEn: 'Street dancer',
    letterColor: Color(0xFFFFB03B),
  ),
  _CharacterInfo(
    id: 'scarlet',
    name: 'Scarlet',
    roleVi: 'Tay guitar rock',
    roleEn: 'Rock guitarist',
    letterColor: Color(0xFFFF6FAE),
  ),
  _CharacterInfo(
    id: 'lyric',
    name: 'Lyric',
    roleVi: 'Ca sĩ cải trang',
    roleEn: 'Singer in disguise',
    letterColor: Color(0xFFCDB6F5),
  ),
];

/// Ba vạch biểu thị mức độ chi tiết Low / Medium / High.
class VesperEffortBars extends StatelessWidget {
  const VesperEffortBars({
    super.key,
    required this.effort,
    required this.activeColor,
    required this.inactiveColor,
  });

  final VesperEffort effort;
  final Color activeColor;
  final Color inactiveColor;

  @override
  Widget build(BuildContext context) {
    final activeCount = switch (effort) {
      VesperEffort.low => 1,
      VesperEffort.medium => 2,
      VesperEffort.high => 3,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          Container(
            width: 2.5,
            height: 5.0 + i * 3.5,
            decoration: BoxDecoration(
              color: i < activeCount ? activeColor : inactiveColor,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
        ],
      ],
    );
  }
}

/// Nút "Vesper · Low" trong ô nhắn tin.
class VesperPickerButton extends StatelessWidget {
  const VesperPickerButton({
    super.key,
    required this.palette,
    required this.outfit,
    required this.effort,
    required this.onTap,
  });

  final SpyPalette palette;
  final VesperOutfit outfit;
  final VesperEffort effort;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final level = vesperEffortLabel(effort);
    return Semantics(
      button: true,
      label: tr(
        'Chọn nhân vật và mức trả lời: Vesper, $level',
        'Choose character and reply length: Vesper, $level',
      ),
      child: Material(
        color: p.textPrimary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 6, 8, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipOval(
                    child: ColoredBox(
                      color: p.accent,
                      child: SizedBox.square(
                        dimension: 32,
                        child: Image.asset(
                          vesperAvatarAsset(outfit),
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    flex: 2,
                    child: Text(
                      'Vesper',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  VesperEffortBars(
                    effort: effort,
                    activeColor: p.textSecondary,
                    inactiveColor: p.textSecondary.withValues(alpha: 0.28),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      level,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_up_rounded,
                    size: 16,
                    color: p.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mở bảng chọn nhân vật, mức trả lời và hạn mức.
/// Trên điện thoại trượt từ dưới lên và dùng chung lướt xuống để tắt của [Dialog].
Future<void> showVesperPicker(
  BuildContext context,
  FerrumController controller,
) {
  final phone = SpySidePanel.isPhone(context);
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: phone ? 0.52 : 0.26),
    builder: (_) => _VesperPickerDialog(controller: controller, phone: phone),
  );
}

class _VesperPickerDialog extends StatefulWidget {
  const _VesperPickerDialog({required this.controller, required this.phone});

  final FerrumController controller;
  final bool phone;

  @override
  State<_VesperPickerDialog> createState() => _VesperPickerDialogState();
}

class _VesperPickerDialogState extends State<_VesperPickerDialog> {
  String? _tappedLockedId;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final chat = c.vesper;
    final phone = widget.phone;
    final media = MediaQuery.of(context);
    final maxHeight = (media.size.height - media.padding.top - (phone ? 40 : 120))
        .clamp(280.0, 620.0);

    return ListenableBuilder(
      listenable: Listenable.merge([c, chat]),
      builder: (context, _) {
        final p = c.palette;
        final effort = chat.effort;
        final radius = phone
            ? const BorderRadius.vertical(top: Radius.circular(30))
            : BorderRadius.circular(26);

        final body = ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: phone ? double.infinity : 412,
            maxHeight: maxHeight,
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              14,
              phone ? 10 : 14,
              14,
              (phone ? media.padding.bottom : 0) + 14,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (phone) ...[
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.textSecondary.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    tr('Nhân vật', 'Characters'),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: p.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                for (final ch in _kCharacters) _characterRow(p, c, ch),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: p.border),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      Text(
                        tr('Mức trả lời', 'Reply length'),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          vesperEffortDescription(effort),
                          textAlign: TextAlign.end,
                          maxLines: 2,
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
                const SizedBox(height: 10),
                _effortRow(p, effort, (next) => chat.effort = next),
                if (chat.tokensLeft case final left?) ...[
                  const SizedBox(height: 12),
                  VesperQuota(
                    palette: p,
                    left: left,
                    resetsAt: chat.tokensResetAt,
                    centered: false,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                ],
              ],
            ),
          ),
        );

        return Dialog(
          alignment: phone ? Alignment.bottomCenter : Alignment.bottomRight,
          insetPadding: phone
              ? EdgeInsets.zero
              : const EdgeInsets.fromLTRB(16, 24, 24, 96),
          backgroundColor: p.dialogSurface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: p.borderStrong),
          ),
          child: body,
        );
      },
    );
  }

  Widget _characterRow(
    SpyPalette p,
    FerrumController c,
    _CharacterInfo ch,
  ) {
    final locked = !ch.unlocked;
    final tappedLocked = locked && _tappedLockedId == ch.id;
    final subtitle = tappedLocked
        ? tr(
            'Chưa ra mắt nên chưa chọn được',
            'Coming soon, not available yet',
          )
        : ch.role;

    final avatar = ch.unlocked
        ? ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: ColoredBox(
              color: p.accent,
              child: SizedBox.square(
                dimension: 44,
                child: Image.asset(
                  vesperAvatarAsset(c.vesperOutfit),
                  fit: BoxFit.cover,
                ),
              ),
            ),
          )
        : Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              // Nền tối để chữ cái màu sáng đọc rõ cả ở chế độ sáng.
              color: const Color(0xFF202026),
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Text(
              ch.name.characters.first,
              style: spyDisplayStyle(p, size: 22).copyWith(
                color: ch.letterColor ?? p.textPrimary,
              ),
            ),
          );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        button: true,
        selected: ch.unlocked,
        label: locked
            ? tr(
                '${ch.name}, chưa ra mắt, đang khóa',
                '${ch.name}, coming soon, locked',
              )
            : '${ch.name}, ${ch.role}',
        child: Material(
          color: ch.unlocked
              ? p.textPrimary.withValues(alpha: 0.09)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              if (locked) {
                setState(() => _tappedLockedId = ch.id);
              } else {
                Navigator.of(context).pop();
              }
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    avatar,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ch.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: locked
                                  ? p.textPrimary.withValues(alpha: 0.78)
                                  : p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: tappedLocked ? p.accent : p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      ch.unlocked
                          ? Icons.check_rounded
                          : Icons.lock_outline_rounded,
                      size: 19,
                      color: ch.unlocked
                          ? p.accent
                          : p.textSecondary.withValues(alpha: 0.65),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _effortRow(
    SpyPalette p,
    VesperEffort current,
    ValueChanged<VesperEffort> onChanged,
  ) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        children: [
          for (final level in VesperEffort.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: level == current,
                label:
                    '${vesperEffortLabel(level)}, ${vesperEffortDescription(level)}',
                excludeSemantics: true,
                child: Material(
                  color: level == current ? p.textPrimary : Colors.transparent,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(level),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            VesperEffortBars(
                              effort: level,
                              activeColor: level == current
                                  ? p.canvas
                                  : p.textPrimary,
                              inactiveColor:
                                  (level == current ? p.canvas : p.textPrimary)
                                      .withValues(alpha: 0.28),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                vesperEffortLabel(level),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: level == current
                                      ? p.canvas
                                      : p.textPrimary,
                                ),
                              ),
                            ),
                          ],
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
