import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart' show SpyJamTag;
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Màu bìa hồ sơ lưu dạng `#RRGGBB`.
Color? spyHexColor(String? value) {
  final hex = (value ?? '').trim().replaceAll('#', '');
  final parsed = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
  return parsed == null ? null : Color(0xFF000000 | parsed);
}

final Map<String, Uint8List> _decoded = {};

/// Ảnh hồ sơ từ link, chuỗi `data:` hoặc file trên máy. Trả về `null` khi
/// chưa có ảnh hoặc không đọc được.
ImageProvider? spyProfileImage(String? raw) {
  final src = raw?.trim() ?? '';
  if (src.isEmpty) return null;
  if (src.startsWith(RegExp('https?://'))) return NetworkImage(src);
  if (src.startsWith('data:image/')) {
    var bytes = _decoded[src];
    if (bytes == null) {
      try {
        bytes = base64Decode(src.substring(src.indexOf(',') + 1));
      } on FormatException {
        return null;
      }
      if (_decoded.length >= 24) _decoded.remove(_decoded.keys.first);
      _decoded[src] = bytes;
    }
    return MemoryImage(bytes);
  }
  final file = File(src);
  return file.existsSync() ? FileImage(file) : null;
}

/// Ảnh tròn, hoặc chữ cái đầu khi chưa có ảnh.
class SpyProfileAvatar extends StatelessWidget {
  const SpyProfileAvatar({
    super.key,
    required this.palette,
    required this.name,
    this.image,
    this.size = 84,
  });

  final SpyPalette palette;
  final String name;
  final String? image;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final provider = spyProfileImage(image);
    final fallback = Center(
      child: Text(
        name.isEmpty
            ? '?'
            : String.fromCharCode(name.runes.first).toUpperCase(),
        style: spyDisplayStyle(p, size: size * 0.42),
      ),
    );
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        shape: BoxShape.circle,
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

/// Thẻ hồ sơ Spy Jam, dùng khi xem người khác và khi xem trước hồ sơ của mình.
class SpyProfileCard extends StatelessWidget {
  const SpyProfileCard({
    super.key,
    required this.palette,
    required this.name,
    required this.handle,
    required this.background,
    this.avatar,
    this.banner,
    this.bannerColor,
    this.status = '',
    this.bio = '',
    this.tags = const [],
    this.online = false,
    this.badge,
    this.actions,
  });

  final SpyPalette palette;
  final String name;
  final String handle;

  /// Màu tấm nền phía sau, để viền ảnh tròn hòa vào đó.
  final Color background;
  final String? avatar;
  final String? banner;
  final Color? bannerColor;
  final String status;
  final String bio;
  final List<SpyJamTag> tags;
  final bool online;
  final String? badge;
  final Widget? actions;

  static const _avatar = 84.0;
  static const _overlap = 42.0;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final cover = spyProfileImage(banner);
    final plain = ColoredBox(color: bannerColor ?? p.surfaceElevated);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: _overlap),
              child: AspectRatio(
                aspectRatio: 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: cover == null
                      ? plain
                      : Image(
                          image: ResizeImage.resizeIfNeeded(960, null, cover),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          errorBuilder: (_, _, _) => plain,
                        ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              bottom: 0,
              child: Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: background,
                      shape: BoxShape.circle,
                    ),
                    child: SpyProfileAvatar(
                      palette: p,
                      name: name,
                      image: avatar,
                      size: _avatar - 8,
                    ),
                  ),
                  if (online)
                    Positioned(
                      right: 5,
                      bottom: 5,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: p.success,
                          shape: BoxShape.circle,
                          border: Border.all(color: background, width: 3),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Flexible(
              child: Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: spyDisplayStyle(p, size: 26),
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: p.surfaceElevated,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge!,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ],
          ],
        ),
        if (handle.isNotEmpty)
          Text(
            '@${handle.replaceFirst('@', '')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        if (status.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            status,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          bio.isEmpty ? tr('Chưa viết giới thiệu.', 'No bio yet.') : bio,
          style: TextStyle(fontSize: 15, height: 1.45, color: p.textSecondary),
        ),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in tags)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    tag.name,
                    style: TextStyle(fontSize: 14, color: p.textPrimary),
                  ),
                ),
            ],
          ),
        ],
        if (actions != null) ...[const SizedBox(height: 18), actions!],
      ],
    );
  }
}
