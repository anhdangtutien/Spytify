import 'package:material_ui/material_ui.dart';

/// White-on-transparent PNG icons extracted from the canonical Figma UI
/// export (Lucide + Spytify brand mark). Tinted at paint time via srcIn.
class SpyIcon extends StatelessWidget {
  const SpyIcon(
    this.name, {
    super.key,
    required this.color,
    this.size = 18,
    this.semanticLabel,
  });

  final String name;
  final Color color;
  final double size;
  final String? semanticLabel;

  static String asset(String name) => 'assets/icons/$name.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset(name),
      width: size,
      height: size,
      fit: BoxFit.contain,
      color: color,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.medium,
      semanticLabel: semanticLabel,
    );
  }
}
