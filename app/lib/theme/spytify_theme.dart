import 'package:material_ui/material_ui.dart';

enum SpyThemeMode {
  dark,
  light,
  liquidGlass,
  christmas,
  christmasLight,
  lunar,
  lunarLight;

  /// Đọc tên đã lưu.
  static SpyThemeMode fromName(String name) => switch (name) {
    'light' || 'liquidGlassLight' => light,
    'liquidGlass' => liquidGlass,
    'christmas' => christmas,
    'christmasLight' => christmasLight,
    'lunar' => lunar,
    'lunarLight' => lunarLight,
    _ => dark,
  };

  bool get isLight =>
      this == light || this == christmasLight || this == lunarLight;

  /// Bản sáng hoặc tối còn lại của cùng một kiểu.
  SpyThemeMode get counterpart => switch (this) {
    dark => light,
    light => dark,
    liquidGlass => light,
    christmas => christmasLight,
    christmasLight => christmas,
    lunar => lunarLight,
    lunarLight => lunar,
  };
}

class SpyAccentPreset {
  const SpyAccentPreset({
    required this.id,
    required this.label,
    required this.labelEn,
    required this.color,
  });

  /// Màu người dùng tự chọn, lưu bằng chính mã `#RRGGBB` trong [id].
  factory SpyAccentPreset.custom(Color color) {
    final rgb = color.toARGB32() & 0xFFFFFF;
    final id = '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
    return SpyAccentPreset(
      id: id,
      label: id,
      labelEn: id,
      color: Color(0xFF000000 | rgb),
    );
  }

  /// Đọc id đã lưu; giá trị lạ thì trở về màu mặc định.
  factory SpyAccentPreset.fromId(String id) {
    for (final preset in kSpyAccentPresets) {
      if (preset.id == id) return preset;
    }
    final color = id.startsWith('#') ? parseHex(id) : null;
    return color == null
        ? kSpyAccentPresets.first
        : SpyAccentPreset.custom(color);
  }

  static Color? parseHex(String text) {
    final hex = text.startsWith('#') ? text.substring(1) : text;
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
    return Color(0xFF000000 | int.parse(hex, radix: 16));
  }

  final String id;
  final String label;
  final String labelEn;
  final Color color;

  bool get isCustom => id.startsWith('#');

  /// Màu thật trên nền đang dùng. Đơn sắc đảo theo nền, còn màu tự chọn quá sát
  /// màu nền thì được kéo ra để nút không biến mất.
  Color resolve({required bool isLight}) {
    if (id == 'titanium') return isLight ? const Color(0xFF0A0A0A) : color;
    final canvas = isLight ? Colors.white : Colors.black;
    if (_contrast(color, canvas) >= 1.6) return color;
    return Color.lerp(color, isLight ? Colors.black : Colors.white, 0.35)!;
  }
}

const List<SpyAccentPreset> kSpyAccentPresets = [
  SpyAccentPreset(
    id: 'rose',
    label: 'Hồng Spy',
    labelEn: 'Spy Rose',
    color: Color(0xFFFF4163),
  ),
  SpyAccentPreset(
    id: 'sky',
    label: 'Xanh trời',
    labelEn: 'Sky',
    color: Color(0xFF38BDF8),
  ),
  SpyAccentPreset(
    id: 'emerald',
    label: 'Lục',
    labelEn: 'Green',
    color: Color(0xFF34D399),
  ),
  SpyAccentPreset(
    id: 'gold',
    label: 'Vàng',
    labelEn: 'Gold',
    color: Color(0xFFFBBF24),
  ),
  SpyAccentPreset(
    id: 'violet',
    label: 'Tím',
    labelEn: 'Violet',
    color: Color(0xFFA78BFA),
  ),
  SpyAccentPreset(
    id: 'orange',
    label: 'Cam',
    labelEn: 'Orange',
    color: Color(0xFFF97316),
  ),
  SpyAccentPreset(
    id: 'cobalt',
    label: 'Xanh dương',
    labelEn: 'Blue',
    color: Color(0xFF3B82F6),
  ),
  SpyAccentPreset(
    id: 'titanium',
    label: 'Đơn sắc',
    labelEn: 'Monochrome',
    color: Color(0xFFFFFFFF),
  ),
];

double _contrast(Color a, Color b) {
  final la = a.computeLuminance() + 0.05;
  final lb = b.computeLuminance() + 0.05;
  return la > lb ? la / lb : lb / la;
}

class SpyPalette {
  const SpyPalette({
    required this.mode,
    required this.canvas,
    required this.background,
    required this.chrome,
    required this.surface,
    required this.surfaceElevated,
    required this.sidebarBg,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.onAccent,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final SpyThemeMode mode;
  final Color canvas;
  final Color background;
  final Color chrome;
  final Color surface;
  final Color surfaceElevated;
  final Color sidebarBg;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color onAccent;
  final Color success;
  final Color warning;
  final Color danger;

  bool get isLight => mode.isLight;

  /// Đen, Trắng và Liquid Glass dùng kính trên nền sóng; Giáng sinh và Tết dùng
  /// mảng màu đặc.
  bool get isGlass => !isChristmas && !isLunar;

  bool get isLiquidGlass => mode == SpyThemeMode.liquidGlass;

  bool get isChristmas =>
      mode == SpyThemeMode.christmas || mode == SpyThemeMode.christmasLight;

  /// Tết: bản tối là sơn mài với hoa mai, bản sáng là hoa đào.
  bool get isLunar =>
      mode == SpyThemeMode.lunar || mode == SpyThemeMode.lunarLight;

  /// Vàng thếp và đỏ son, chỉ dùng cho hoạ tiết Tết.
  Color get festiveGold =>
      isLight ? const Color(0xFFC98A12) : const Color(0xFFF5BE3B);
  Color get festiveRed =>
      isLight ? const Color(0xFFC8232C) : const Color(0xFFE0382F);

  /// Màu cánh hoa: mai vàng ở bản tối, đào hồng ở bản sáng.
  Color get blossom => isLight ? const Color(0xFFEF7F9C) : festiveGold;

  /// Màu hạt của sóng nền: theme Tết nhuộm sóng theo đỏ son hoặc hồng đào.
  Color get waveInk => isLunar ? (isLight ? blossom : festiveRed) : textPrimary;

  /// Nút phát chính: kính lỏng dùng nút trắng để không chọi với màu của bài hát.
  Color get playFill => isLiquidGlass ? textPrimary : accent;
  Color get onPlayFill => isLiquidGlass ? canvas : onAccent;

  Color get dialogSurface => isGlass
      ? (isLight
            ? const Color(0xFFFFFFFF)
            : (isLiquidGlass
                  ? const Color(0xFF1A1820)
                  : const Color(0xFF101010)))
      : surface;

  static SpyPalette of(SpyThemeMode mode, Color accent) {
    const ink = Color(0xFF0A0A0A);
    final onAccent = _contrast(accent, ink) >= _contrast(accent, Colors.white)
        ? ink
        : Colors.white;
    switch (mode) {
      case SpyThemeMode.dark:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFF000000),
          background: const Color(0x00000000),
          chrome: const Color(0x9E101010),
          surface: const Color(0x9E101010),
          surfaceElevated: const Color(0xB81C1C1C),
          sidebarBg: const Color(0x9E101010),
          border: const Color(0x1AFFFFFF),
          borderStrong: const Color(0x33FFFFFF),
          textPrimary: const Color(0xFFFFFFFF),
          textSecondary: const Color(0xFFB8B8B8),
          textMuted: const Color(0xFF969696),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF34D399),
          warning: const Color(0xFFFBBF24),
          danger: const Color(0xFFF87171),
        );
      case SpyThemeMode.light:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFFFFFFFF),
          background: const Color(0x00FFFFFF),
          chrome: const Color(0xA8FFFFFF),
          surface: const Color(0xA8FFFFFF),
          surfaceElevated: const Color(0xCCF2F2F2),
          sidebarBg: const Color(0xA8FFFFFF),
          border: const Color(0x1A000000),
          borderStrong: const Color(0x33000000),
          textPrimary: const Color(0xFF0A0A0A),
          textSecondary: const Color(0xFF444444),
          textMuted: const Color(0xFF5C5C5C),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF047857),
          warning: const Color(0xFFB45309),
          danger: const Color(0xFFDC2626),
        );
      case SpyThemeMode.liquidGlass:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFF0C0B12),
          background: const Color(0x000C0B12),
          chrome: const Color(0x3D08070C),
          surface: const Color(0x3D08070C),
          surfaceElevated: const Color(0x24FFFFFF),
          sidebarBg: const Color(0x3D08070C),
          border: const Color(0x2EFFFFFF),
          borderStrong: const Color(0x57FFFFFF),
          textPrimary: const Color(0xFFFFFFFF),
          textSecondary: const Color(0xDEFFFFFF),
          textMuted: const Color(0xC2FFFFFF),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF34D399),
          warning: const Color(0xFFFBBF24),
          danger: const Color(0xFFF87171),
        );
      case SpyThemeMode.christmas:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFF06110D),
          background: const Color(0xFF06110D),
          chrome: const Color(0xFF091712),
          surface: const Color(0xFF10231B),
          surfaceElevated: const Color(0xFF163126),
          sidebarBg: const Color(0xFF091712),
          border: const Color(0xFF1A382B),
          borderStrong: const Color(0xFF275340),
          textPrimary: const Color(0xFFE6F0EB),
          textSecondary: const Color(0xFFB7D5C5),
          textMuted: const Color(0xFF86B59F),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF34D399),
          warning: const Color(0xFFFBBF24),
          danger: const Color(0xFFF87171),
        );
      case SpyThemeMode.christmasLight:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFFEDF2F8),
          background: const Color(0xFFEDF2F8),
          chrome: const Color(0xFFF7FAFD),
          surface: const Color(0xFFF7FAFD),
          surfaceElevated: const Color(0xFFE2EBF4),
          sidebarBg: const Color(0xFFF7FAFD),
          border: const Color(0xFFCCD9E7),
          borderStrong: const Color(0xFFB6C8DC),
          textPrimary: const Color(0xFF14222C),
          textSecondary: const Color(0xFF394B5C),
          textMuted: const Color(0xFF5C6F82),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF059669),
          warning: const Color(0xFFD97706),
          danger: const Color(0xFFDC2626),
        );
      case SpyThemeMode.lunar:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFF1C0608),
          background: const Color(0xFF1C0608),
          chrome: const Color(0xFF26090B),
          surface: const Color(0xFF330D0F),
          surfaceElevated: const Color(0xFF461516),
          sidebarBg: const Color(0xFF26090B),
          border: const Color(0xFF552021),
          borderStrong: const Color(0xFF85402F),
          textPrimary: const Color(0xFFFFF3DC),
          textSecondary: const Color(0xFFEFCFAA),
          textMuted: const Color(0xFFD0A282),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF34D399),
          warning: const Color(0xFFFBBF24),
          danger: const Color(0xFFFF8A80),
        );
      case SpyThemeMode.lunarLight:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFFFBE9EB),
          background: const Color(0xFFFBE9EB),
          chrome: const Color(0xFFFFF7F7),
          surface: const Color(0xFFFFF7F7),
          surfaceElevated: const Color(0xFFF7DADF),
          sidebarBg: const Color(0xFFFFF7F7),
          border: const Color(0xFFEFC8CF),
          borderStrong: const Color(0xFFDDA3AE),
          textPrimary: const Color(0xFF3A1015),
          textSecondary: const Color(0xFF64303A),
          textMuted: const Color(0xFF7D4751),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF047857),
          warning: const Color(0xFFB45309),
          danger: const Color(0xFFB91C1C),
        );
    }
  }
}

const String kSpyTextFont = 'Be Vietnam Pro';
const String kSpyDisplayFont = 'Phudu';

/// Kiểu chữ tiêu đề lớn. Phudu chỉ có dáng chữ hoa nên không dùng cho đoạn văn.
TextStyle spyDisplayStyle(
  SpyPalette p, {
  required double size,
  FontWeight weight = FontWeight.w700,
}) => TextStyle(
  fontFamily: kSpyDisplayFont,
  fontFamilyFallback: const [kSpyTextFont],
  fontSize: size,
  fontWeight: weight,
  height: 1.1,
  color: p.textPrimary,
);

ThemeData buildSpytifyThemeData(SpyPalette p) {
  final brightness = p.isLight ? Brightness.light : Brightness.dark;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: Colors.transparent,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.onAccent,
      secondary: p.accent,
      onSecondary: p.onAccent,
      error: p.danger,
      onError: Colors.white,
      surface: p.surface,
      onSurface: p.textPrimary,
    ),
    dividerColor: p.border,
    dialogTheme: DialogThemeData(backgroundColor: p.dialogSurface),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.isLight
          ? const Color(0xFF0A0A0A)
          : const Color(0xFF1C1C1C),
      contentTextStyle: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Color(0xFFF8FAFC),
      ),
      actionTextColor: p.accent,
      behavior: SnackBarBehavior.floating,
      elevation: 10,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: p.isLight ? const Color(0xFF444444) : p.borderStrong,
        ),
      ),
    ),
    fontFamily: kSpyTextFont,
    fontFamilyFallback: const [
      'Plus Jakarta Sans',
      'Segoe UI Emoji',
      'Segoe UI Symbol',
      'Segoe UI',
    ],
    textTheme: TextTheme(
      headlineMedium: spyDisplayStyle(p, size: 28),
      titleLarge: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: p.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: p.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        color: p.textSecondary,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: p.textMuted,
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      activeTrackColor: p.accent,
      inactiveTrackColor: p.border,
      thumbColor: Colors.white,
    ),
  );
}
