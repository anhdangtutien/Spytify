import 'dart:io';

import 'package:flutter/foundation.dart';

/// Writable locations per platform. Mirrors `snutify_appdata_dir()` in
/// `core/src/security.rs`, so Dart and Rust share one data folder.
class AppPaths {
  static String? _env(String key) {
    final value = Platform.environment[key];
    return value == null || value.isEmpty ? null : value;
  }

  /// `%APPDATA%\snutify` on Windows, `Library/Application Support/snutify`
  /// inside the app container on iOS, `~/.spytify` on macOS, Linux (the same
  /// folder as the 1.x app) and Android, where `NativeCore.kt` points HOME to the
  /// app's private files. Null under `flutter test`, so tests never touch
  /// the developer's own data.
  static String? get dataDir {
    if (kIsWeb) return null;
    if (Platform.isWindows) {
      final base = _env('APPDATA');
      return base == null ? null : '$base\\snutify';
    }
    if (Platform.isIOS) {
      final home = _env('HOME');
      return home == null ? null : '$home/Library/Application Support/snutify';
    }
    if (Platform.isMacOS || Platform.isLinux || Platform.isAndroid) {
      final home = _env('HOME');
      return home == null || _env('FLUTTER_TEST') != null
          ? null
          : '$home/.spytify';
    }
    return null;
  }

  static File? dataFile(String name) {
    final dir = dataDir;
    return dir == null ? null : File('$dir${Platform.pathSeparator}$name');
  }

  /// User-visible folder: Downloads on a computer; on iOS the app's Documents
  /// folder, which shows up in the Files app and over the cable; on Android the
  /// app's own folder on shared storage.
  static String? get userFilesDir {
    if (kIsWeb) return null;
    if (Platform.isIOS) {
      final home = _env('HOME');
      return home == null ? null : '$home/Documents';
    }
    if (Platform.isAndroid) return _env('SPYTIFY_USER_FILES');
    final profile = _env(Platform.isWindows ? 'USERPROFILE' : 'HOME');
    return profile == null
        ? null
        : '$profile${Platform.pathSeparator}Downloads';
  }
}
