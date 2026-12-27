import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/platform/app_paths.dart';

/// Bridge to the desktop runners: `windows/runner/flutter_window.cpp`,
/// `macos/Runner/MainFlutterWindow.swift`, `linux/runner/my_application.cc`.
/// All calls are no-ops (or null) on platforms/test environments without the
/// native handler, so widget tests stay green.
class Win32Bridge {
  static const MethodChannel _channel = MethodChannel('spytify/platform');

  /// App tự vẽ thanh tiêu đề và viền cửa sổ. macOS và Linux dùng khung cửa sổ
  /// có sẵn của hệ điều hành.
  static bool drawsWindowFrame = !kIsWeb && Platform.isWindows;

  static bool get _hasRunner =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  /// [onOpenLink] nhận link `spytify://` được mở khi app đang chạy.
  /// [onTrayMenu] mở menu của app ở khay hệ thống, trả về `false` thì Windows
  /// hiện menu có sẵn thay thế.
  static void setTrayActionHandler(
    void Function(String action)? handler, {
    Future<bool> Function()? onTrayMenu,
    void Function(String link)? onOpenLink,
  }) {
    if (!_hasRunner) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'trayAction' && call.arguments is String) {
        handler?.call(call.arguments as String);
      } else if (call.method == 'openLink' && call.arguments is String) {
        onOpenLink?.call(call.arguments as String);
      } else if (call.method == 'trayMenu') {
        return await onTrayMenu?.call() ?? false;
      }
      return null;
    });
    if (Platform.isMacOS) {
      // macOS đưa link qua sự kiện, không qua tham số dòng lệnh.
      _invoke('ready').then((link) {
        if (link is String && link.isNotEmpty) onOpenLink?.call(link);
      });
    }
  }

  static Future<Object?> _invoke(
    String method, [
    Object? arguments,
    bool onAndroid = false,
    bool onIOS = false,
  ]) async {
    if (!_hasRunner &&
        !(onAndroid && Platform.isAndroid) &&
        !(onIOS && Platform.isIOS)) {
      return null;
    }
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

  /// Ngôn ngữ của menu ở khay hệ thống.
  static Future<void> setLanguage(String code) async {
    await _invoke('setLanguage', code == 'vi');
  }

  static Future<void> hideToTray() async {
    await _invoke('windowHideToTray');
  }

  /// Hiện lại cửa sổ đang ẩn hoặc thu nhỏ, đưa lên trước.
  static Future<void> showWindow() async {
    await _invoke('windowShow');
  }

  /// Thoát hẳn app, kể cả khi đang chọn ẩn xuống khay lúc đóng cửa sổ.
  static Future<void> quit() async {
    await _invoke('windowQuit');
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
    final result = await _invoke(
      'pickAudioFile',
      spyLanguage == 'vi',
      true,
      true,
    );
    return result is String && result.isNotEmpty ? result : null;
  }

  static Future<String?> pickFolder() async {
    // iOS apps only see their own files: use the Documents folder, which the
    // user fills from the Files app or over the cable.
    if (Platform.isIOS) return AppPaths.userFilesDir;
    final result = await _invoke('pickFolder', spyLanguage == 'vi', true);
    return result is String && result.isNotEmpty ? result : null;
  }

  static Future<String?> pickImageFile() async {
    final result = await _invoke(
      'pickImageFile',
      spyLanguage == 'vi',
      true,
      true,
    );
    return result is String && result.isNotEmpty ? result : null;
  }

  static Future<void> setFloatingMiniPlayer(bool enabled) async {
    await _invoke(
      enabled ? 'windowEnterFloatingMini' : 'windowExitFloatingMini',
    );
  }

  static Future<void> playWavFile(String path) async {
    if (path.trim().isEmpty) return;
    await _invoke('playWavFile', path);
  }

  static Future<void> playRingtoneMp3(
    String path, {
    bool loop = true,
    int volume = 950,
  }) async {
    if (path.trim().isEmpty) return;
    await _invoke('playRingtoneMp3', {
      'path': path,
      'loop': loop,
      'volume': volume.clamp(0, 1000),
    });
  }

  static Future<void> stopRingtoneMp3() async {
    await _invoke('stopRingtoneMp3');
  }

  /// Tường lửa Windows có cho điện thoại trong mạng kết nối vào app không. Hệ
  /// điều hành khác tự hỏi người dùng nên luôn trả về `true`.
  static Future<bool> isRemoteAllowed() async {
    if (!Platform.isWindows) return true;
    return await _invoke('remoteFirewallAllowed') != false;
  }

  /// Xin quyền quản trị để cho phép qua tường lửa. Trả về `false` khi người
  /// dùng từ chối hoặc Windows không cho.
  static Future<bool> allowRemote() async =>
      await _invoke('remoteFirewallAllow') == true;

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
      } else if (Platform.isIOS || Platform.isAndroid) {
        await _channel.invokeMethod<void>('openUrl', trimmed);
      } else if (Platform.isMacOS) {
        await Process.start('open', [trimmed], mode: ProcessStartMode.detached);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [
          trimmed,
        ], mode: ProcessStartMode.detached);
      }
    } catch (_) {}
  }

  /// Registers the `spytify://` URI scheme for the current Windows user
  /// (`HKCU\Software\Classes\spytify`) without requiring admin privileges.
  static Future<void> registerSpytifyUriProtocol() async {
    if (!Platform.isWindows) return;
    try {
      final exe = Platform.resolvedExecutable;
      if (exe.isEmpty) return;
      final cmd = '"$exe" "%1"';
      await Process.run('reg.exe', [
        'add',
        r'HKCU\Software\Classes\spytify',
        '/ve',
        '/d',
        'URL:Spytify Protocol',
        '/f',
      ]);
      await Process.run('reg.exe', [
        'add',
        r'HKCU\Software\Classes\spytify',
        '/v',
        'URL Protocol',
        '/d',
        '',
        '/f',
      ]);
      await Process.run('reg.exe', [
        'add',
        r'HKCU\Software\Classes\spytify\shell\open\command',
        '/ve',
        '/d',
        cmd,
        '/f',
      ]);
    } catch (_) {}
  }

  static Future<String?> saveClipboardImageToTempFile() async {
    if (!Platform.isWindows) return null;
    try {
      final outPath =
          '${Directory.systemTemp.path}${Platform.pathSeparator}spytify_clip_${DateTime.now().millisecondsSinceEpoch}.png';
      final escaped = outPath.replaceAll("'", "''");
      final script =
          "Add-Type -AssemblyName System.Windows.Forms; "
          "Add-Type -AssemblyName System.Drawing; "
          "if ([System.Windows.Forms.Clipboard]::ContainsImage()) { "
          "\$img = [System.Windows.Forms.Clipboard]::GetImage(); "
          "\$img.Save('$escaped', [System.Drawing.Imaging.ImageFormat]::Png); "
          "\$img.Dispose(); Write-Output 'OK' }";
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-Sta',
        '-Command',
        script,
      ]);
      if (res.exitCode == 0 &&
          res.stdout.toString().contains('OK') &&
          File(outPath).existsSync()) {
        return outPath;
      }
    } catch (_) {}
    return null;
  }
}
