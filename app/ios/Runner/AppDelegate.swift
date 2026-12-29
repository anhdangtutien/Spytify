import AVFoundation
import Flutter
import MediaPlayer
import PhotosUI
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
  private var channel: FlutterMethodChannel?
  private var artworkSource = ""
  private var artwork: MPMediaItemArtwork?
  private var pendingImageResult: FlutterResult?
  private var pendingAudioResult: FlutterResult?
  private var pendingFolderResult: FlutterResult?

  private static let mixWithOthersPrefKey = "spytify_mix_with_other_apps"
  private static let duckWithOthersPrefKey = "spytify_duck_with_other_apps"
  private var mixWithOtherApps: Bool {
    get { UserDefaults.standard.bool(forKey: Self.mixWithOthersPrefKey) }
    set { UserDefaults.standard.set(newValue, forKey: Self.mixWithOthersPrefKey) }
  }
  private var duckWithOtherApps: Bool {
    get { UserDefaults.standard.bool(forKey: Self.duckWithOthersPrefKey) }
    set { UserDefaults.standard.set(newValue, forKey: Self.duckWithOthersPrefKey) }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // `.playback` keeps music going on the lock screen and with the mute switch on.
    // Request ~23ms (~1024 frames) IO buffer so CoreAudio doesn't underrun/crackle
    // on Bluetooth, AirPods, or when the screen locks.
    configureAudioSession()
    activateAudioSession()
    observeAudioSession()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    engineBridge.pluginRegistry
      .registrar(forPlugin: "SpyCanvasVideoPlugin")?
      .register(SpyCanvasVideoViewFactory(), withId: "spytify/canvas_video")
    let channel = FlutterMethodChannel(
      name: "spytify/platform",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "nowPlaying":
        self?.updateNowPlaying(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "setMixWithOtherApps":
        if let args = call.arguments as? [String: Any] {
          self?.mixWithOtherApps = (args["mix"] as? Bool) ?? false
          self?.duckWithOtherApps = (args["duck"] as? Bool) ?? false
        } else {
          self?.mixWithOtherApps = (call.arguments as? Bool) ?? false
        }
        self?.configureAudioSession()
        self?.activateAudioSession()
        if self?.duckWithOtherApps != true {
          self?.send("unduck")
        }
        result(nil)
      case "canvasVideoSync":
        if let args = call.arguments as? [String: Any] {
          NotificationCenter.default.post(
            name: SpyCanvasVideoView.syncNotification,
            object: nil,
            userInfo: args)
        }
        result(nil)
      case "openUrl":
        if let raw = call.arguments as? String, let url = URL(string: raw) {
          UIApplication.shared.open(url)
        }
        result(nil)
      case "pickImageFile":
        self?.pickImageFile(result: result)
      case "pickAudioFile":
        self?.pickAudioFile(result: result)
      case "pickFolder":
        self?.pickFolder(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
    registerRemoteCommands()
  }

  // MARK: - Audio session

  private func configureAudioSession() {
    let session = AVAudioSession.sharedInstance()
    let options: AVAudioSession.CategoryOptions = mixWithOtherApps ? [.mixWithOthers] : []
    try? session.setCategory(.playback, mode: .default, options: options)
    try? session.setPreferredIOBufferDuration(0.0232)
  }

  private func activateAudioSession() {
    try? AVAudioSession.sharedInstance().setActive(true)
  }

  private func observeAudioSession() {
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(audioInterrupted(_:)),
      name: AVAudioSession.interruptionNotification, object: nil)
    center.addObserver(
      self, selector: #selector(audioRouteChanged(_:)),
      name: AVAudioSession.routeChangeNotification, object: nil)
    center.addObserver(
      self, selector: #selector(mediaServicesReset),
      name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
    center.addObserver(
      self, selector: #selector(secondaryAudioHintChanged(_:)),
      name: AVAudioSession.silenceSecondaryAudioHintNotification, object: nil)
    center.addObserver(
      self, selector: #selector(appDidBecomeActive),
      name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  @objc private func secondaryAudioHintChanged(_ note: Notification) {
    guard mixWithOtherApps && duckWithOtherApps,
      let raw = note.userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt,
      let type = AVAudioSession.SilenceSecondaryAudioHintType(rawValue: raw)
    else { return }
    if type == .begin {
      send("duck", 0.25)
    } else {
      send("unduck")
    }
  }

  @objc private func appDidBecomeActive() {
    if duckWithOtherApps {
      send("unduck")
    }
  }

  @objc private func audioInterrupted(_ note: Notification) {
    guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      let type = AVAudioSession.InterruptionType(rawValue: raw)
    else { return }
    if type == .began {
      RustAudio.interrupted()
    } else {
      let options = AVAudioSession.InterruptionOptions(
        rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
      activateAudioSession()
      RustAudio.interruptionEnded(shouldResume: options.contains(.shouldResume))
    }
    notifyAudioSessionChanged()
  }

  @objc private func audioRouteChanged(_ note: Notification) {
    guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
      AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
    else { return }
    // Headphones were unplugged: pause instead of switching to the speaker.
    send("pause")
  }

  @objc private func mediaServicesReset() {
    configureAudioSession()
    activateAudioSession()
    RustAudio.interruptionEnded(shouldResume: true)
    notifyAudioSessionChanged()
  }

  private func notifyAudioSessionChanged() {
    send("audioSessionChanged")
  }

  private func send(_ method: String, _ arguments: Any? = nil) {
    DispatchQueue.main.async { self.channel?.invokeMethod(method, arguments: arguments) }
  }

  // MARK: - Photo Picker (album covers, avatars, banners, chat images)

  private func pickImageFile(result: @escaping FlutterResult) {
    pendingImageResult?(nil)
    pendingImageResult = result
    var config = PHPickerConfiguration()
    config.filter = .images
    config.selectionLimit = 1
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    DispatchQueue.main.async {
      guard let root = self.topViewController() else {
        self.pendingImageResult?(nil)
        self.pendingImageResult = nil
        return
      }
      root.present(picker, animated: true)
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? self.window
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    let callback = pendingImageResult
    pendingImageResult = nil
    guard let provider = results.first?.itemProvider else {
      callback?(nil)
      return
    }
    if provider.canLoadObject(ofClass: UIImage.self) {
      provider.loadObject(ofClass: UIImage.self) { object, _ in
        guard let image = object as? UIImage,
          let data = image.jpegData(compressionQuality: 0.92)
        else {
          DispatchQueue.main.async { callback?(nil) }
          return
        }
        let dir = FileManager.default.temporaryDirectory
          .appendingPathComponent("picked", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("img_\(Int(Date().timeIntervalSince1970 * 1000)).jpg")
        do {
          try data.write(to: target)
          DispatchQueue.main.async { callback?(target.path) }
        } catch {
          DispatchQueue.main.async { callback?(nil) }
        }
      }
    } else {
      callback?(nil)
    }
  }

  // MARK: - Audio File Picker (Local Music on iOS)

  private func pickAudioFile(result: @escaping FlutterResult) {
    pendingAudioResult?(nil)
    pendingAudioResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    DispatchQueue.main.async {
      guard let root = self.topViewController() else {
        self.pendingAudioResult?(nil)
        self.pendingAudioResult = nil
        return
      }
      root.present(picker, animated: true)
    }
  }

  private func pickFolder(result: @escaping FlutterResult) {
    pendingFolderResult?(nil)
    pendingFolderResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.delegate = self
    picker.allowsMultipleSelection = false
    DispatchQueue.main.async {
      guard let root = self.topViewController() else {
        self.pendingFolderResult?(nil)
        self.pendingFolderResult = nil
        return
      }
      root.present(picker, animated: true)
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if let folderCallback = pendingFolderResult {
      pendingFolderResult = nil
      guard let picked = urls.first else {
        folderCallback(nil)
        return
      }
      importFolderToDocuments(picked, callback: folderCallback)
      return
    }
    let callback = pendingAudioResult
    pendingAudioResult = nil
    guard let picked = urls.first else {
      callback?(nil)
      return
    }
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    guard let docs else {
      callback?(picked.path)
      return
    }
    let target = docs.appendingPathComponent(picked.lastPathComponent)
    do {
      if FileManager.default.fileExists(atPath: target.path) {
        try FileManager.default.removeItem(at: target)
      }
      try FileManager.default.copyItem(at: picked, to: target)
      callback?(target.path)
    } catch {
      callback?(picked.path)
    }
  }

  private func importFolderToDocuments(_ folderUrl: URL, callback: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      let granted = folderUrl.startAccessingSecurityScopedResource()
      defer {
        if granted { folderUrl.stopAccessingSecurityScopedResource() }
      }
      let fm = FileManager.default
      guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
        DispatchQueue.main.async { callback(folderUrl.path) }
        return
      }
      // If user picked a folder already inside our Documents sandbox, scan it directly.
      let standardizedPicked = folderUrl.standardizedFileURL.path
      let standardizedDocs = docs.standardizedFileURL.path
      if standardizedPicked == standardizedDocs || standardizedPicked.hasPrefix(standardizedDocs + "/") {
        DispatchQueue.main.async { callback(standardizedPicked) }
        return
      }

      let audioExts: Set<String> = [
        "mp3", "flac", "wav", "m4a", "aac", "ogg", "opus", "alac", "aiff", "aif", "wma",
      ]
      let folderName = folderUrl.lastPathComponent.isEmpty ? "Imported" : folderUrl.lastPathComponent
      let destDir = docs
        .appendingPathComponent("Music", isDirectory: true)
        .appendingPathComponent(folderName, isDirectory: true)
      try? fm.createDirectory(at: destDir, withIntermediateDirectories: true)

      if let enumerator = fm.enumerator(
        at: folderUrl,
        includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
        options: [.skipsHiddenFiles]
      ) {
        for case let fileUrl as URL in enumerator {
          let ext = fileUrl.pathExtension.lowercased()
          guard audioExts.contains(ext) else { continue }
          let target = destDir.appendingPathComponent(fileUrl.lastPathComponent)
          let srcSize = (try? fileUrl.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
          let dstSize = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -2
          if fm.fileExists(atPath: target.path) && srcSize > 0 && srcSize == dstSize {
            continue
          }
          if fm.fileExists(atPath: target.path) {
            try? fm.removeItem(at: target)
          }
          try? fm.copyItem(at: fileUrl, to: target)
        }
      }
      DispatchQueue.main.async { callback(destDir.path) }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if let folderCallback = pendingFolderResult {
      pendingFolderResult = nil
      folderCallback(nil)
    }
    if let audioCallback = pendingAudioResult {
      pendingAudioResult = nil
      audioCallback(nil)
    }
  }

  // MARK: - Lock screen and Control Center

  private func registerRemoteCommands() {
    let commands = MPRemoteCommandCenter.shared()
    let bindings: [(MPRemoteCommand, String)] = [
      (commands.playCommand, "play"),
      (commands.pauseCommand, "pause"),
      (commands.togglePlayPauseCommand, "togglePause"),
      (commands.nextTrackCommand, "next"),
      (commands.previousTrackCommand, "prev"),
    ]
    for (command, method) in bindings {
      command.isEnabled = true
      command.addTarget { [weak self] _ in
        self?.activateAudioSession()
        self?.send(method)
        return .success
      }
    }
    commands.changePlaybackPositionCommand.isEnabled = true
    commands.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else {
        return .commandFailed
      }
      self?.send("seek", event.positionTime)
      return .success
    }
  }

  private func updateNowPlaying(_ args: [String: Any]) {
    let center = MPNowPlayingInfoCenter.default()
    guard args["hasTrack"] as? Bool == true else {
      center.nowPlayingInfo = nil
      return
    }
    let isPlaying = args["isPlaying"] as? Bool ?? false
    let title = args["title"] as? String ?? ""
    let artist = args["artist"] as? String ?? ""
    let album = (args["album"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: title,
      MPMediaItemPropertyArtist: artist,
      MPMediaItemPropertyAlbumTitle: (album?.isEmpty == false) ? album! : "Spytify",
      MPNowPlayingInfoPropertyElapsedPlaybackTime: args["position"] as? Double ?? 0,
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? (args["speed"] as? Double ?? 1.0) : 0.0,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
    ]
    if let duration = args["duration"] as? Double, duration > 0 {
      info[MPMediaItemPropertyPlaybackDuration] = duration
    }
    let source = args["artwork"] as? String ?? ""
    if source != artworkSource {
      artworkSource = source
      artwork = nil
      loadArtwork(source)
    }
    if let artwork {
      info[MPMediaItemPropertyArtwork] = artwork
    } else {
      let fallbackImg = renderBrandedFallbackArtwork(title: title)
      info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: fallbackImg.size) { _ in
        fallbackImg
      }
    }
    center.nowPlayingInfo = info
  }

  /// Generates a clean Spytify-branded lock-screen cover when a track has no artwork.
  private func renderBrandedFallbackArtwork(title: String) -> UIImage {
    let size = CGSize(width: 512, height: 512)
    let renderer = UIGraphicsImageRenderer(size: size)
    return renderer.image { ctx in
      let cg = ctx.cgContext
      let colors = [
        UIColor(red: 0.06, green: 0.07, blue: 0.11, alpha: 1).cgColor,
        UIColor(red: 0.14, green: 0.06, blue: 0.12, alpha: 1).cgColor,
      ]
      if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors as CFArray,
        locations: [0, 1]
      ) {
        cg.drawLinearGradient(
          gradient,
          start: CGPoint(x: 0, y: 0),
          end: CGPoint(x: size.width, y: size.height),
          options: []
        )
      }
      // Subtle Spytify accent glow ring.
      UIColor(red: 1.0, green: 0.255, blue: 0.388, alpha: 0.18).setFill()
      cg.fillEllipse(in: CGRect(x: 116, y: 116, width: 280, height: 280))
      let symbolConfig = UIImage.SymbolConfiguration(pointSize: 120, weight: .semibold)
      if let note = UIImage(systemName: "waveform", withConfiguration: symbolConfig)?
        .withTintColor(UIColor(red: 1.0, green: 0.255, blue: 0.388, alpha: 1), renderingMode: .alwaysOriginal)
      {
        let rect = CGRect(
          x: (size.width - note.size.width) / 2,
          y: (size.height - note.size.height) / 2 - 20,
          width: note.size.width,
          height: note.size.height
        )
        note.draw(in: rect)
      }
      let badge = "SPYTIFY" as NSString
      let attrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 34, weight: .black),
        .foregroundColor: UIColor.white.withAlphaComponent(0.9),
        .kern: 4.0,
      ]
      let textSize = badge.size(withAttributes: attrs)
      badge.draw(
        at: CGPoint(x: (size.width - textSize.width) / 2, y: size.height - 96),
        withAttributes: attrs
      )
    }
  }

  private func loadArtwork(_ source: String) {
    let url: URL?
    if source.hasPrefix("https://") {
      url = URL(string: source)
    } else if source.hasPrefix("/") {
      url = URL(fileURLWithPath: source)
    } else {
      url = nil
    }
    guard let url else { return }
    fetchArtwork([sharperYouTubeFrame(url), url].compactMap { $0 }, for: source)
  }

  /// `hqdefault.jpg` is only 270 px high once its bars are cut off. YouTube
  /// answers 404 when a video has no larger frame.
  private func sharperYouTubeFrame(_ url: URL) -> URL? {
    let parts = url.pathComponents
    guard url.host == "i.ytimg.com", parts.count == 4, parts[1] == "vi" else { return nil }
    return URL(string: "https://i.ytimg.com/vi/\(parts[2])/maxresdefault.jpg")
  }

  /// The lock screen shows covers as they are, so cut out the centre square.
  /// YouTube's 4:3 frames also carry black bars above and below the 16:9 picture.
  private func squareCover(_ image: UIImage, from url: URL) -> UIImage {
    guard let cg = image.cgImage else { return image }
    let width = CGFloat(cg.width)
    var height = CGFloat(cg.height)
    if url.host == "i.ytimg.com", width * 3 == height * 4 { height = width * 9 / 16 }
    let side = min(width, height).rounded(.down)
    let square = CGRect(
      x: ((width - side) / 2).rounded(.down),
      y: ((CGFloat(cg.height) - side) / 2).rounded(.down),
      width: side,
      height: side
    )
    guard let cropped = cg.cropping(to: square) else { return image }
    return UIImage(cgImage: cropped, scale: 1, orientation: image.imageOrientation)
  }

  private func fetchArtwork(_ urls: [URL], for source: String) {
    guard let url = urls.first else { return }
    URLSession.shared.dataTask(with: url) { [weak self] data, response, _ in
      let status = (response as? HTTPURLResponse)?.statusCode ?? 200
      guard status == 200, let data, let full = UIImage(data: data) else {
        DispatchQueue.main.async {
          guard let self, self.artworkSource == source else { return }
          self.fetchArtwork(Array(urls.dropFirst()), for: source)
        }
        return
      }
      guard let image = self?.squareCover(full, from: url) else { return }
      DispatchQueue.main.async {
        guard let self, self.artworkSource == source else { return }
        let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        self.artwork = artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] = artwork
      }
    }.resume()
  }
}

/// Calls the C functions exported by `core/src/ios_support.rs`.
private enum RustAudio {
  private static let handle: UnsafeMutableRawPointer? = {
    guard let frameworks = Bundle.main.privateFrameworksPath else { return nil }
    return dlopen("\(frameworks)/ferrum_core.framework/ferrum_core", RTLD_NOW)
  }()

  static func interrupted() {
    typealias Function = @convention(c) () -> Void
    guard let symbol = dlsym(handle, "ferrum_ios_audio_interrupted") else { return }
    unsafeBitCast(symbol, to: Function.self)()
  }

  static func interruptionEnded(shouldResume: Bool) {
    typealias Function = @convention(c) (Bool) -> Void
    guard let symbol = dlsym(handle, "ferrum_ios_audio_interruption_ended") else { return }
    unsafeBitCast(symbol, to: Function.self)(shouldResume)
  }
}

/// Native muted vertical-crop AVPlayer platform view for Canvas mode on iOS.
private final class SpyCanvasVideoViewFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    SpyCanvasVideoView(frame: frame, args: args as? [String: Any] ?? [:])
  }
}

private final class SpyCanvasVideoView: NSObject, FlutterPlatformView {
  static let syncNotification = Notification.Name("spytify.canvasVideoSync")

  private let container: _CanvasPlayerContainer
  private let player: AVPlayer
  private var endObserver: NSObjectProtocol?
  private var syncObserver: NSObjectProtocol?

  init(frame: CGRect, args: [String: Any]) {
    let rawUrl = args["url"] as? String ?? ""
    let startSec = args["startSec"] as? Double ?? 0
    let playing = args["playing"] as? Bool ?? true
    let item = URL(string: rawUrl).map { AVPlayerItem(url: $0) }
    self.player = AVPlayer(playerItem: item)
    self.player.isMuted = true
    self.player.actionAtItemEnd = .none
    self.container = _CanvasPlayerContainer(frame: frame, player: self.player)
    super.init()

    if startSec > 0.5 {
      let target = CMTime(seconds: startSec, preferredTimescale: 600)
      self.player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }
    if playing {
      self.player.play()
    }
    self.endObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime,
      object: item,
      queue: .main
    ) { [weak self] _ in
      self?.player.seek(to: .zero)
      self?.player.play()
    }
    self.syncObserver = NotificationCenter.default.addObserver(
      forName: Self.syncNotification,
      object: nil,
      queue: .main
    ) { [weak self] note in
      guard let self, let info = note.userInfo else { return }
      let shouldPlay = info["playing"] as? Bool ?? false
      if shouldPlay {
        self.player.play()
      } else {
        self.player.pause()
      }
    }
  }

  deinit {
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    if let syncObserver { NotificationCenter.default.removeObserver(syncObserver) }
    player.pause()
    player.replaceCurrentItem(with: nil)
  }

  func view() -> UIView { container }
}

private final class _CanvasPlayerContainer: UIView {
  private let playerLayer: AVPlayerLayer

  init(frame: CGRect, player: AVPlayer) {
    self.playerLayer = AVPlayerLayer(player: player)
    self.playerLayer.videoGravity = .resizeAspectFill
    super.init(frame: frame)
    backgroundColor = .black
    clipsToBounds = true
    layer.addSublayer(playerLayer)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    playerLayer.frame = bounds
  }
}
