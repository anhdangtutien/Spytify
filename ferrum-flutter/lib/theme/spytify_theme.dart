import 'package:material_ui/material_ui.dart';

enum SpyThemeMode {
  liquidGlassDark,
  liquidGlassLight,
  dark,
  light,
  christmas,
  christmasLight,
}

class SpyAccentPreset {
  const SpyAccentPreset({
    required this.id,
    required this.label,
    required this.color,
  });

  final String id;
  final String label;
  final Color color;
}

const List<SpyAccentPreset> kSpyAccentPresets = [
  SpyAccentPreset(id: 'rose', label: 'Spy Rose', color: Color(0xFFFF2A55)),
  SpyAccentPreset(id: 'sky', label: 'Cyber Sky', color: Color(0xFF38BDF8)),
  SpyAccentPreset(
    id: 'emerald',
    label: 'Matrix Green',
    color: Color(0xFF10B981),
  ),
  SpyAccentPreset(
    id: 'violet',
    label: 'Phantom Violet',
    color: Color(0xFFA855F7),
  ),
  SpyAccentPreset(id: 'gold', label: 'Solar Gold', color: Color(0xFFFACC15)),
  SpyAccentPreset(
    id: 'titanium',
    label: 'Titanium White',
    color: Color(0xFFE4E4E7),
  ),
  SpyAccentPreset(
    id: 'orange',
    label: 'Agent Orange',
    color: Color(0xFFF97316),
  ),
  SpyAccentPreset(id: 'cobalt', label: 'Cobalt Blue', color: Color(0xFF3B82F6)),
];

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

  bool get isLight =>
      mode == SpyThemeMode.light ||
      mode == SpyThemeMode.liquidGlassLight ||
      mode == SpyThemeMode.christmasLight;

  bool get isGlass =>
      mode == SpyThemeMode.liquidGlassDark ||
      mode == SpyThemeMode.liquidGlassLight;

  bool get isChristmas =>
      mode == SpyThemeMode.christmas || mode == SpyThemeMode.christmasLight;

  Color get dialogSurface => isGlass
      ? (isLight ? const Color(0xFFFFFFFF) : const Color(0xFF111114))
      : surface;

  static SpyPalette of(SpyThemeMode mode, Color accent) {
    final onAccent = accent.computeLuminance() > 0.55
        ? const Color(0xFF09090B)
        : Colors.white;
    switch (mode) {
      case SpyThemeMode.liquidGlassDark:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFF070810),
          background: const Color(0x38080A12),
          chrome: const Color(0x660B0D18),
          surface: const Color(0x52121522),
          surfaceElevated: const Color(0x6E1B1F30),
          sidebarBg: const Color(0x590A0C15),
          border: const Color(0x0FFFFFFF),
          borderStrong: const Color(0x1CFFFFFF),
          textPrimary: const Color(0xFFFFFFFF),
          textSecondary: const Color(0xFFA0A0AA),
          textMuted: const Color(0xFF71717A),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF10B981),
          warning: const Color(0xFFF59E0B),
          danger: const Color(0xFFEF4444),
        );
      case SpyThemeMode.liquidGlassLight:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFFD2E3F8),
          background: const Color(0x3DF4F8FF),
          chrome: const Color(0x6BFFFFFF),
          surface: const Color(0x6BFFFFFF),
          surfaceElevated: const Color(0x8CFFFFFF),
          sidebarBg: const Color(0x61FFFFFF),
          border: const Color(0xBDFFFFFF),
          borderStrong: const Color(0xF0FFFFFF),
          textPrimary: const Color(0xFF0F172A),
          textSecondary: const Color(0xFF334155),
          textMuted: const Color(0xFF52627A),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF059669),
          warning: const Color(0xFFD97706),
          danger: const Color(0xFFDC2626),
        );
      case SpyThemeMode.dark:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFF060608),
          background: const Color(0xFF060608),
          chrome: const Color(0xFF08080B),
          surface: const Color(0xFF0E0E12),
          surfaceElevated: const Color(0xFF16161C),
          sidebarBg: const Color(0xFF07070A),
          border: const Color(0x0CFFFFFF),
          borderStrong: const Color(0x18FFFFFF),
          textPrimary: const Color(0xFFFFFFFF),
          textSecondary: const Color(0xFFA0A0AA),
          textMuted: const Color(0xFF71717A),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF10B981),
          warning: const Color(0xFFF59E0B),
          danger: const Color(0xFFEF4444),
        );
      case SpyThemeMode.light:
        return SpyPalette(
          mode: mode,
          canvas: const Color(0xFFECE9E2),
          background: const Color(0xFFECE9E2),
          chrome: const Color(0xFFF4F2EC),
          surface: const Color(0xFFFFFFFF),
          surfaceElevated: const Color(0xFFE5E1D8),
          sidebarBg: const Color(0xFFF4F2EC),
          border: const Color(0xFFD8D3C8),
          borderStrong: const Color(0xFFC7C1B4),
          textPrimary: const Color(0xFF1F242D),
          textSecondary: const Color(0xFF434A56),
          textMuted: const Color(0xFF69707D),
          accent: accent,
          onAccent: onAccent,
          success: const Color(0xFF059669),
          warning: const Color(0xFFD97706),
          danger: const Color(0xFFDC2626),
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
    }
  }
}

class SpyHairlineDivider extends StatelessWidget {
  const SpyHairlineDivider({super.key, required this.palette});

  final SpyPalette palette;

  @override
  Widget build(BuildContext context) {
    final color = palette.isLight
        ? const Color(0x180F172A)
        : (palette.isChristmas
              ? const Color(0x1AA7F3D0)
              : const Color(0x1CFFFFFF));
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.transparent, color, color, Colors.transparent],
          stops: const [0.0, 0.1, 0.9, 1.0],
        ),
      ),
    );
  }
}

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
      backgroundColor:
          p.isLight ? const Color(0xFF0F172A) : const Color(0xFF181B26),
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
          color: p.isLight ? const Color(0xFF334155) : p.borderStrong,
        ),
      ),
    ),
    fontFamily: 'Spotify Mix',
    fontFamilyFallback: const [
      'Plus Jakarta Sans',
      'Montserrat',
      'Segoe UI Emoji',
      'Segoe UI Symbol',
      'Segoe UI',
    ],
    textTheme: TextTheme(
      headlineMedium: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        color: p.textPrimary,
      ),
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
