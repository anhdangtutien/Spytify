import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Ảnh của một máy chủ, hoặc chữ viết tắt khi chưa có ảnh.
class SpyServerIcon extends StatelessWidget {
  const SpyServerIcon({
    super.key,
    required this.palette,
    required this.name,
    this.icon = '',
    this.image,
    this.official = false,
    this.size = 48,
  });

  final SpyPalette palette;
  final String name;

  /// Link ảnh hoặc chữ viết tắt lưu trên cloud.
  final String icon;

  /// Ảnh vừa chọn trên máy, ưu tiên hơn [icon].
  final ImageProvider? image;
  final bool official;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final provider =
        image ?? (icon.startsWith('http') ? NetworkImage(icon) : null);
    final label = icon.isEmpty || icon.startsWith(RegExp('https?:|data:'))
        ? String.fromCharCodes(name.trim().runes.take(2)).toUpperCase()
        : icon;
    final fallback = Center(
      child: official
          ? SpyIcon('spytify_mark', size: size * 0.58, color: p.accent)
          : Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontSize: size * 0.34,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
    );
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: provider == null
          ? fallback
          : Image(
              image: ResizeImage.resizeIfNeeded(pixels, null, provider),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}
