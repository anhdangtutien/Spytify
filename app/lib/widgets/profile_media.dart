import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';

final Map<String, Uint8List> _profileDataUriCache = {};

Uint8List? _decodeDataImageUri(String source) {
  final clean = source.trim();
  final cached = _profileDataUriCache[clean];
  if (cached != null) return cached;
  final comma = clean.indexOf(',');
  if (comma < 0) return null;
  try {
    final bytes = base64Decode(clean.substring(comma + 1));
    if (_profileDataUriCache.length > 40) {
      _profileDataUriCache.remove(_profileDataUriCache.keys.first);
    }
    _profileDataUriCache[clean] = bytes;
    return bytes;
  } catch (_) {
    return null;
  }
}

bool _isNetworkUrl(String source) =>
    source.startsWith('http://') || source.startsWith('https://');

/// Ảnh hồ sơ có thể là link, ảnh nhúng dạng data URI hoặc file trên máy.
bool hasProfileMedia(String? source) {
  if (source == null || source.trim().isEmpty) return false;
  final clean = source.trim();
  if (_isNetworkUrl(clean) || clean.startsWith('data:image/')) {
    return true;
  }
  return File(clean).existsSync();
}

Widget buildProfileMediaImage(
  String source, {
  double? width,
  double? height,
  required Widget fallback,
}) {
  final clean = source.trim();
  if (clean.startsWith('data:image/')) {
    final bytes = _decodeDataImageUri(clean);
    if (bytes == null) return fallback;
    return Image.memory(
      bytes,
      width: width,
      height: height,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
      cacheWidth: 1024,
    );
  }
  if (_isNetworkUrl(clean)) {
    return Image.network(
      clean,
      width: width,
      height: height,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => fallback,
      cacheWidth: 1024,
    );
  }
  return Image.file(
    File(clean),
    width: width,
    gaplessPlayback: true,
    height: height,
    fit: BoxFit.cover,
    filterQuality: FilterQuality.high,
    errorBuilder: (_, _, _) => fallback,
    cacheWidth: 1024,
  );
}

/// Các hình có sẵn khi người dùng chưa tải ảnh riêng.
const List<String> kSpyAvatarIcons = [
  'spytify_mark',
  'user',
  'headphones',
  'layers',
  'heart',
  'music',
];

/// Ảnh đại diện của người đang dùng app.
class SpyProfileAvatar extends StatelessWidget {
  const SpyProfileAvatar({
    super.key,
    required this.controller,
    required this.size,
  });

  final FerrumController controller;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final preset = c.profileAvatarPreset.clamp(0, kSpyAvatarIcons.length - 1);
    final icon = Center(
      child: SpyIcon(
        kSpyAvatarIcons[preset],
        size: size * 0.5,
        color: p.textPrimary,
      ),
    );
    final source = c.profileAvatarPath;
    return ClipOval(
      child: ColoredBox(
        color: p.surfaceElevated,
        child: SizedBox.square(
          dimension: size,
          child: c.authSession.authenticated && hasProfileMedia(source)
              ? buildProfileMediaImage(
                  source!,
                  width: size,
                  height: size,
                  fallback: icon,
                )
              : icon,
        ),
      ),
    );
  }
}
