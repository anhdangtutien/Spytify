import 'dart:convert';

import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Ảnh của một máy chủ, hoặc chữ viết tắt khi chưa có ảnh.
final Map<String, MemoryImage> _serverIconDataUriCache = {};

MemoryImage? _decodeServerIconDataUri(String clean) {
  final cached = _serverIconDataUriCache[clean];
  if (cached != null) return cached;
  final comma = clean.indexOf(',');
  if (comma <= 0) return null;
  try {
    final provider = MemoryImage(base64Decode(clean.substring(comma + 1)));
    if (_serverIconDataUriCache.length > 32) {
      _serverIconDataUriCache.remove(_serverIconDataUriCache.keys.first);
    }
    _serverIconDataUriCache[clean] = provider;
    return provider;
  } catch (_) {
    return null;
  }
}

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
    final clean = icon.trim();
    ImageProvider? resolved = image;
    if (resolved == null && clean.isNotEmpty) {
      if (clean.startsWith('http://') || clean.startsWith('https://')) {
        resolved = NetworkImage(clean);
      } else if (clean.startsWith('data:image/')) {
        resolved = _decodeServerIconDataUri(clean);
      }
    }
    final provider = resolved;
    final label = clean.isEmpty || clean.startsWith(RegExp('https?:|data:'))
        ? String.fromCharCodes(name.trim().runes.take(2)).toUpperCase()
        : clean;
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
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}
