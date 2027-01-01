import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private static let miniSize = NSSize(width: 420, height: 124)
  private var savedFrame: NSRect?
  private var channel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    contentViewController = flutterViewController
    title = "Spytify"
    // Đóng chỉ ẩn cửa sổ, bấm icon ở Dock là mở lại.
    isReleasedWhenClosed = false
    let area = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
    setContentSize(NSSize(width: min(1440, area.width), height: min(900, area.height - 28)))
    center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "spytify/platform", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
    self.channel = channel

    super.awakeFromNib()
  }

  // Nút đóng chỉ ẩn cửa sổ, app cần biết để tắt mic đang mở.
  override func close() {
    super.close()
    channel?.invokeMethod("trayAction", arguments: "hidden")
  }

  /// Các lệnh từ `lib/platform/win32_bridge.dart`.
  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let app = NSApp.delegate as? AppDelegate
    let vi = call.arguments as? Bool ?? false
    switch call.method {
    case "ready":
      app?.channel = channel
      result(app?.takePendingLink())
    case "pickAudioFile":
      pick(vi ? "Chọn file nhạc" : "Choose a music file", types: ["public.audio"], result)
    case "pickImageFile":
      pick(vi ? "Chọn ảnh" : "Choose an image", types: ["public.image"], result)
    case "pickFolder":
      pick(vi ? "Chọn thư mục nhạc" : "Choose a music folder", types: nil, result)
    case "windowEnterFloatingMini":
      enterMini()
      result(nil)
    case "windowExitFloatingMini":
      exitMini()
      result(nil)
    case "windowDrag":
      if let event = NSApp.currentEvent { performDrag(with: event) }
      result(nil)
    case "windowMinimize":
      miniaturize(nil)
      result(nil)
    case "windowHideToTray":
      orderOut(nil)
      channel?.invokeMethod("trayAction", arguments: "hidden")
      result(nil)
    case "windowClose":
      result(nil)
      NSApp.terminate(nil)
    case "windowSetMinimizeToTray":
      app?.keepRunning = vi
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// `types` là nil thì chọn thư mục.
  private func pick(_ message: String, types: [String]?, _ result: @escaping FlutterResult) {
    let panel = NSOpenPanel()
    panel.message = message
    panel.canChooseDirectories = types == nil
    panel.canChooseFiles = types != nil
    panel.allowsMultipleSelection = false
    if let types = types { panel.allowedFileTypes = types }
    panel.beginSheetModal(for: self) { response in
      result(response == .OK ? panel.url?.path : nil)
    }
  }

  private func enterMini() {
    if styleMask.contains(.fullScreen) { return }
    savedFrame = frame
    styleMask = [.borderless, .fullSizeContentView]
    level = .floating
    let area = (screen ?? NSScreen.main)?.visibleFrame ?? frame
    let size = Self.miniSize
    setFrame(
      NSRect(
        x: area.maxX - size.width - 24, y: area.minY + 24, width: size.width, height: size.height),
      display: true)
  }

  private func exitMini() {
    guard let saved = savedFrame else { return }
    savedFrame = nil
    level = .normal
    styleMask = [.titled, .closable, .miniaturizable, .resizable]
    setFrame(saved, display: true)
    makeKeyAndOrderFront(nil)
  }

  // Cửa sổ không viền mặc định không nhận phím.
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}
