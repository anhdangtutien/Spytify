import AVFoundation
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var channel: FlutterMethodChannel?
  private var artworkSource = ""
  private var artwork: MPMediaItemArtwork?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // `.playback` keeps music going on the lock screen and with the mute switch on.
    // Request ~23ms (~1024 frames) IO buffer so CoreAudio doesn't underrun/crackle
    // on Bluetooth, AirPods, or when the screen locks.
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .default)
    try? session.setPreferredIOBufferDuration(0.0232)
    activateAudioSession()
    observeAudioSession()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "spytify/platform",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "nowPlaying":
        self?.updateNowPlaying(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "openUrl":
        if let raw = call.arguments as? String, let url = URL(string: raw) {
          UIApplication.shared.open(url)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
    registerRemoteCommands()
  }

  // MARK: - Audio session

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
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .default)
    try? session.setPreferredIOBufferDuration(0.0232)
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
      command.addTarget { [weak self] _ in
        self?.activateAudioSession()
        self?.send(method)
        return .success
      }
    }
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
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: args["title"] as? String ?? "",
      MPMediaItemPropertyArtist: args["artist"] as? String ?? "",
      MPNowPlayingInfoPropertyElapsedPlaybackTime: args["position"] as? Double ?? 0,
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? (args["speed"] as? Double ?? 1.0) : 0.0,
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
    if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
    center.nowPlayingInfo = info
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
    URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
      guard let data, let image = UIImage(data: data) else { return }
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
