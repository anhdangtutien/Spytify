import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_spot.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';
import 'package:spytify_ferrum/widgets/theme_art.dart';
import 'package:spytify_ferrum/widgets/wave_picker.dart';

/// Chọn nền và màu nhấn, dùng chung cho máy tính và điện thoại.
class SpyAppearancePicker extends StatelessWidget {
  const SpyAppearancePicker({super.key, required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final en = c.locale == 'en';
    final custom = c.accentPreset.isCustom;
    final seasonal = [
      for (final mode in const [
        SpyThemeMode.lunar,
        SpyThemeMode.lunarLight,
        SpyThemeMode.christmas,
        SpyThemeMode.christmasLight,
      ])
        if (c.isThemeOffered(mode)) mode,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _tiles(const [
          SpyThemeMode.dark,
          SpyThemeMode.light,
          SpyThemeMode.liquidGlass,
        ]),
        if (c.themeMode == SpyThemeMode.liquidGlass) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 16, color: p.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    en
                        ? 'Liquid Glass takes its background from the song that is playing and bends light at the edges of the bars, so it uses more GPU.'
                        : 'Liquid Glass lấy màu nền từ bài đang phát và bẻ cong ánh sáng ở mép các thanh, nên dùng GPU nhiều hơn bình thường.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: p.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (seasonal.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            tr('Theo mùa', 'Seasonal'),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          _tiles(seasonal),
        ],
        const SizedBox(height: 20),
        Text(
          en ? 'Accent colour' : tr('Màu nhấn', 'Accent color'),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final preset in kSpyAccentPresets)
              _AccentSwatch(
                label: en ? preset.labelEn : preset.label,
                color: preset.resolve(isLight: p.isLight),
                palette: p,
                selected: c.accentPreset.id == preset.id,
                onTap: () => c.setAccentPreset(preset),
              ),
            _AccentSwatch(
              label: en ? 'Custom colour' : tr('Màu tự chọn', 'Custom color'),
              color: custom ? c.accentPreset.color : null,
              palette: p,
              selected: custom,
              onTap: () => showAccentColorDialog(context, c),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          custom
              ? '${en ? 'Custom colour' : tr('Màu tự chọn', 'Custom color')} ${c.accentPreset.id}'
              : (en ? c.accentPreset.labelEn : c.accentPreset.label),
          style: TextStyle(fontSize: 14, color: p.textSecondary),
        ),
        const SizedBox(height: 20),
        Text(
          tr('Sóng nền', 'Background wave'),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        SpyWaveTile(controller: c),
        const SizedBox(height: 20),
        Text(
          'Vesper',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final cards = [
              _style(
                VesperStyle.mixed,
                tr('Kết hợp', 'Mixed'),
                tr(
                  'Chibi ngoài trang, anime khi trò chuyện',
                  'Chibi on pages, anime in chat',
                ),
                Icons.auto_awesome_rounded,
              ),
              _style(
                VesperStyle.chibi,
                'Chibi',
                tr('Nhỏ nhắn ở mọi chỗ', 'Small and cute everywhere'),
                Icons.child_care_rounded,
              ),
              _style(
                VesperStyle.anime,
                'Anime',
                tr('Dáng người thật ở mọi chỗ', 'Full-size everywhere'),
                Icons.face_rounded,
              ),
            ];
            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: cards,
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [for (final card in cards) Expanded(child: card)],
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        Text(
          tr('Chỗ đứng của Vesper', 'Where Vesper stands'),
          style: TextStyle(fontSize: 14, color: p.textSecondary),
        ),
        const SizedBox(height: 8),
        SpyOptionPair(
          left: _vesper(
            VesperSpot.stand,
            tr('Đứng ở góc', 'In the corner'),
            tr('Cả người, ở mọi trang', 'Full view, on every page'),
            Icons.accessibility_new_rounded,
          ),
          right: _vesper(
            VesperSpot.card,
            tr('Thẻ gọn', 'Compact card'),
            tr(
              'Thẻ ở Sóng, nút tròn ở trang khác',
              'Card on My Wave, round button elsewhere',
            ),
            Icons.view_agenda_rounded,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          en ? 'Icon set' : tr('Bộ icon', 'Icon set'),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final columns = constraints.maxWidth >= 420 ? 3 : 1;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final set in SpyIconSet.values)
                  SizedBox(
                    width:
                        (constraints.maxWidth - gap * (columns - 1)) / columns,
                    child: _IconSetTile(
                      set: set,
                      label: en ? set.labelEn : set.label,
                      palette: p,
                      selected: c.iconSet == set,
                      onTap: () => c.setIconSet(set),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _style(
    VesperStyle style,
    String title,
    String subtitle,
    IconData icon,
  ) => SpyOptionCard(
    palette: controller.palette,
    title: title,
    subtitle: subtitle,
    icon: icon,
    selected: controller.vesperStyle == style,
    onTap: () => controller.vesperStyle = style,
  );

  Widget _vesper(
    VesperSpot spot,
    String title,
    String subtitle,
    IconData icon,
  ) => SpyOptionCard(
    palette: controller.palette,
    title: title,
    subtitle: subtitle,
    icon: icon,
    selected: controller.vesperSpot == spot,
    onTap: () => controller.vesperSpot = spot,
  );

  /// Ô chọn theme: ba ô một hàng, riêng cặp tối sáng của mùa thì đi theo đôi.
  Widget _tiles(List<SpyThemeMode> modes) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 10.0;
      final columns = modes.length == 3
          ? 3
          : constraints.maxWidth >= 640 && modes.length > 2
          ? 4
          : 2;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final mode in modes)
            SizedBox(
              width: (constraints.maxWidth - gap * (columns - 1)) / columns,
              child: _ThemeTile(
                label: _label(mode),
                preview: SpyPalette.of(mode, controller.palette.accent),
                current: controller.palette,
                selected: controller.themeMode == mode,
                onTap: () => controller.setThemeMode(mode),
              ),
            ),
        ],
      );
    },
  );

  static String _label(SpyThemeMode mode) => switch (mode) {
    SpyThemeMode.dark => tr('Đen', 'Black'),
    SpyThemeMode.light => tr('Trắng', 'White'),
    SpyThemeMode.liquidGlass => 'Liquid Glass',
    SpyThemeMode.christmas => tr('Giáng sinh', 'Christmas'),
    SpyThemeMode.christmasLight => tr('Giáng sinh sáng', 'Light Christmas'),
    SpyThemeMode.lunar => tr('Tết', 'Lunar New Year'),
    SpyThemeMode.lunarLight => tr('Tết sáng', 'Light Lunar New Year'),
  };
}

/// Bảng Giao diện mở nhanh từ menu, cùng nội dung với trang Cài đặt.
Future<void> showAppearanceDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final p = controller.palette;
      return Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SpyGlass(
            palette: p,
            blurEnabled: !controller.profile.lowPowerEffects,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            controller.locale == 'en' ? 'Theme' : 'Giao diện',
                            style: spyDisplayStyle(p, size: 26),
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Đóng', 'Close'),
                          onPressed: () => Navigator.of(context).pop(),
                          color: p.textPrimary,
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SpyAppearancePicker(controller: controller),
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

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.label,
    required this.preview,
    required this.current,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final SpyPalette preview;
  final SpyPalette current;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: preview.canvas,
        borderRadius: shape,
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          child: Container(
            height: 92,
            foregroundDecoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(
                color: selected ? current.accent : current.borderStrong,
                width: selected ? 3 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: shape,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Tranh nằm trên, chừa hàng dưới cho tên theme.
                  Positioned(
                    left: 0,
                    top: 0,
                    right: 0,
                    height: 58,
                    child: SpyThemeArt(preview: preview),
                  ),
                  Positioned(
                    left: 10,
                    right: 8,
                    bottom: 9,
                    // Tên dài trên điện thoại thì thu nhỏ thay vì cắt chữ.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: preview.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  if (selected)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: current.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: current.onAccent,
                          ),
                        ),
                      ),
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

/// Ô chọn bộ icon, hiện sẵn vài icon của chính bộ đó.
class _IconSetTile extends StatelessWidget {
  const _IconSetTile({
    required this.set,
    required this.label,
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final SpyIconSet set;
  final String label;
  final SpyPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final shape = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: p.surface,
        borderRadius: shape,
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            decoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(
                color: selected ? p.accent : p.borderStrong,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SpyIconTheme(
                  set: set,
                  child: Wrap(
                    spacing: 10,
                    children: [
                      for (final icon in const [
                        Icons.search_rounded,
                        Icons.play_arrow_rounded,
                        Icons.favorite_rounded,
                      ])
                        Icon(icon, size: 24, color: p.textPrimary),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.label,
    required this.color,
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final String label;

  /// Null khi chưa chọn màu riêng, ô hiện dải màu thay cho một màu.
  final Color? color;
  final SpyPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = this.color;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? palette.textPrimary : Colors.transparent,
                width: 2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                gradient: color == null
                    ? SweepGradient(
                        colors: [
                          for (var hue = 0; hue <= 360; hue += 60)
                            HSVColor.fromAHSV(1, hue % 360, 0.75, 1).toColor(),
                        ],
                      )
                    : null,
              ),
              child: color == null
                  ? const Icon(Icons.add_rounded, size: 18, color: Colors.black)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Mở bảng chọn màu nhấn bất kỳ. Cả app đổi màu ngay khi kéo, chỉ lưu khi bấm
/// Xong; đóng bằng cách khác thì trở về màu cũ.
Future<void> showAccentColorDialog(
  BuildContext context,
  FerrumController controller,
) async {
  final previous = controller.accentPreset;
  final accepted = await showDialog<bool>(
    context: context,
    builder: (_) => _AccentColorDialog(controller: controller),
  );
  if (accepted ?? false) {
    controller.setAccentPreset(controller.accentPreset);
  } else {
    controller.previewAccentPreset(previous);
  }
}

class _AccentColorDialog extends StatefulWidget {
  const _AccentColorDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_AccentColorDialog> createState() => _AccentColorDialogState();
}

class _AccentColorDialogState extends State<_AccentColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.controller.palette.accent);
  late final TextEditingController _hex = TextEditingController(
    text: SpyAccentPreset.custom(_hsv.toColor()).id,
  );

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _apply(HSVColor next, {bool fromText = false}) {
    setState(() => _hsv = next);
    final preset = SpyAccentPreset.custom(next.toColor());
    if (!fromText) _hex.text = preset.id;
    widget.controller.previewAccentPreset(preset);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final p = c.palette;
        final en = c.locale == 'en';
        return Dialog(
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: SpyGlass(
              palette: p,
              blurEnabled: !c.profile.lowPowerEffects,
              padding: const EdgeInsets.all(18),
              child: Material(
                type: MaterialType.transparency,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        en ? 'Accent colour' : tr('Màu nhấn', 'Accent color'),
                        style: spyDisplayStyle(p, size: 26),
                      ),
                      Center(child: SpyGrainLogo(controller: c, width: 200)),
                      _ColorSlider(
                        label: en ? 'Hue' : tr('Sắc màu', 'Hue'),
                        value: _hsv.hue / 360,
                        palette: p,
                        colors: [
                          for (var hue = 0; hue <= 360; hue += 60)
                            HSVColor.fromAHSV(1, hue % 360, 1, 1).toColor(),
                        ],
                        // 360 độ trùng với 0 độ nên dừng ngay trước đó.
                        onChanged: (v) => _apply(_hsv.withHue(v * 359.9)),
                      ),
                      _ColorSlider(
                        label: en ? 'Saturation' : tr('Độ đậm', 'Saturation'),
                        value: _hsv.saturation,
                        palette: p,
                        colors: [
                          _hsv.withSaturation(0).toColor(),
                          _hsv.withSaturation(1).toColor(),
                        ],
                        onChanged: (v) => _apply(_hsv.withSaturation(v)),
                      ),
                      _ColorSlider(
                        label: en ? 'Brightness' : tr('Độ sáng', 'Brightness'),
                        value: _hsv.value,
                        palette: p,
                        colors: [
                          _hsv.withValue(0).toColor(),
                          _hsv.withValue(1).toColor(),
                        ],
                        onChanged: (v) => _apply(_hsv.withValue(v)),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _hex,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp('[#0-9a-fA-F]'),
                          ),
                          LengthLimitingTextInputFormatter(7),
                        ],
                        style: TextStyle(fontSize: 15, color: p.textPrimary),
                        decoration: InputDecoration(
                          labelText: en
                              ? 'Colour code'
                              : tr('Mã màu', 'Color code'),
                          hintText: '#FF4163',
                          labelStyle: TextStyle(color: p.textSecondary),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: p.borderStrong),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: p.textPrimary,
                              width: 2,
                            ),
                          ),
                        ),
                        onChanged: (text) {
                          final color = SpyAccentPreset.parseHex(text);
                          if (color == null) return;
                          _apply(HSVColor.fromColor(color), fromText: true);
                        },
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(false),
                            style: TextButton.styleFrom(
                              foregroundColor: p.textPrimary,
                              minimumSize: const Size(72, 44),
                            ),
                            child: Text(en ? 'Cancel' : tr('Hủy', 'Cancel')),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () => Navigator.of(context).pop(true),
                            style: FilledButton.styleFrom(
                              backgroundColor: p.accent,
                              foregroundColor: p.onAccent,
                              minimumSize: const Size(88, 44),
                            ),
                            child: Text(en ? 'Done' : 'Xong'),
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
    );
  }
}

class _ColorSlider extends StatelessWidget {
  const _ColorSlider({
    required this.label,
    required this.value,
    required this.palette,
    required this.colors,
    required this.onChanged,
  });

  final String label;
  final double value;
  final SpyPalette palette;
  final List<Color> colors;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(
            label,
            style: TextStyle(fontSize: 14, color: palette.textSecondary),
          ),
        ),
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 12,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: palette.borderStrong),
                  gradient: LinearGradient(colors: colors),
                ),
              ),
              SliderTheme(
                data: SliderThemeData(
                  trackHeight: 0,
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  thumbColor: Colors.white,
                  overlayColor: palette.borderStrong,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 10,
                    elevation: 3,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 22,
                  ),
                ),
                child: Slider(
                  value: value.clamp(0.0, 1.0),
                  semanticFormatterCallback: (v) =>
                      '$label ${(v * 100).round()}%',
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
