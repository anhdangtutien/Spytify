import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  /// Đóng cửa sổ mà nhạc vẫn phát, theo cài đặt chạy nền của app.
  var keepRunning = true
  weak var channel: FlutterMethodChannel?
  private var pendingLink: String?

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return !keepRunning
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag { mainFlutterWindow?.makeKeyAndOrderFront(nil) }
    return true
  }

  override func application(_ application: NSApplication, open urls: [URL]) {
    for url in urls where url.scheme == "spytify" {
      if let channel = channel {
        channel.invokeMethod("openLink", arguments: url.absoluteString)
      } else {
        pendingLink = url.absoluteString
      }
    }
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
  }

  /// Link mở app lần đầu, Dart hỏi khi đã sẵn sàng.
  func takePendingLink() -> String? {
    defer { pendingLink = nil }
    return pendingLink
  }
}
