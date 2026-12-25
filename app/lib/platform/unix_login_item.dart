import 'dart:io';

/// Bật hoặc tắt tự mở Spytify khi đăng nhập máy: LaunchAgent trên macOS,
/// `~/.config/autostart` trên Linux.
Future<void> setUnixLoginItem(bool enabled) async {
  final home = Platform.environment['HOME'];
  if (home == null || home.isEmpty) return;
  final (file, content) = Platform.isMacOS
      ? (
          File('$home/Library/LaunchAgents/stream.spytify.app.plist'),
          launchAgentPlist(Platform.resolvedExecutable),
        )
      : (
          File(
            '${Platform.environment['XDG_CONFIG_HOME'] ?? '$home/.config'}'
            '/autostart/spytify.desktop',
          ),
          // AppImage chạy từ thư mục tạm, đường dẫn thật nằm ở biến APPIMAGE.
          autostartEntry(
            Platform.environment['APPIMAGE'] ?? Platform.resolvedExecutable,
          ),
        );
  try {
    if (enabled) {
      await file.parent.create(recursive: true);
      await file.writeAsString(content);
    } else if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}

String launchAgentPlist(String executable) {
  final path = executable
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
  return '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>stream.spytify.app</string>
	<key>ProgramArguments</key><array><string>$path</string></array>
	<key>RunAtLoad</key><true/>
</dict>
</plist>
''';
}

String autostartEntry(String executable) {
  // Quy tắc của Desktop Entry: đặt trong ngoặc kép, thoát các ký tự đặc biệt.
  final path = executable
      .replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}')
      .replaceAll('\\', r'\\')
      .replaceAll('%', '%%');
  return '[Desktop Entry]\nType=Application\nName=Spytify\n'
      'Exec="$path"\nIcon=spytify\nTerminal=false\n';
}
