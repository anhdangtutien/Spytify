import 'dart:io';

import 'package:flutter/services.dart';

/// Bridge to the Win32 runner (`windows/runner/flutter_window.cpp`).
/// All calls are no-ops (or null) on platforms/test environments without the
/// native handler, so widget tests stay green.
class Win32Bridge {
  static const MethodChannel _channel = MethodChannel('spytify/platform');

  static Future<Object?> _invoke(String method, [Object? arguments]) async {
    if (!Platform.isWindows) return null;
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<void> dragWindow() async {
    await _invoke('windowDrag');
  }

  static Future<void> startResize(String edge) async {
    await _invoke('windowStartResize', edge);
  }

  static Future<void> minimizeWindow() async {
    await _invoke('windowMinimize');
  }

  static Future<void> setMinimizeToTray(bool enabled) async {
    await _invoke('windowSetMinimizeToTray', enabled);
  }

  static Future<void> hideToTray() async {
    await _invoke('windowHideToTray');
  }

  static Future<bool> toggleMaximizeWindow() async {
    final result = await _invoke('windowToggleMaximize');
    return result == true;
  }

  static Future<bool> isWindowMaximized() async {
    final result = await _invoke('windowIsMaximized');
    return result == true;
  }

  static Future<void> closeWindow() async {
    await _invoke('windowClose');
  }

  static Future<String?> pickAudioFile() async {
    final result = await _invoke('pickAudioFile');
    return result is String && result.isNotEmpty ? result : null;
  }

  static Future<String?> pickFolder() async {
    final result = await _invoke('pickFolder');
    return result is String && result.isNotEmpty ? result : null;
  }

  static Future<String?> pickImageFile() async {
    final result = await _invoke('pickImageFile');
    return result is String && result.isNotEmpty ? result : null;
  }

  static Future<void> setFloatingMiniPlayer(bool enabled) async {
    await _invoke(
      enabled ? 'windowEnterFloatingMini' : 'windowExitFloatingMini',
    );
  }

  static Future<void> openExternalUrl(String url) async {
    final trimmed = url.trim();
    if (!trimmed.startsWith('https://') && !trimmed.startsWith('http://')) {
      return;
    }
    try {
      if (Platform.isWindows) {
        await Process.start('rundll32', [
          'url.dll,FileProtocolHandler',
          trimmed,
        ], mode: ProcessStartMode.detached);
      } else if (Platform.isMacOS) {
        await Process.start('open', [
          trimmed,
        ], mode: ProcessStartMode.detached);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [
          trimmed,
        ], mode: ProcessStartMode.detached);
      }
    } catch (_) {}
  }
}
