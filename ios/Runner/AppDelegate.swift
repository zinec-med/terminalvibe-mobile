import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var voice: Voice?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Notifications are shown while the app is open, too, and a tap on one arrives.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TerminalVibeVoice") {
      voice = Voice(FlutterMethodChannel(name: "terminalvibe/speak", binaryMessenger: registrar.messenger()))
    }
  }
}

/// Reads replies aloud.
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
  private let speech = AVSpeechSynthesizer()
  private let channel: FlutterMethodChannel
  private var ids: [ObjectIdentifier: String] = [:]

  init(_ channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    speech.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(nil) }
      switch call.method {
      case "speak":
        guard let a = call.arguments as? [String: String], let id = a["id"], let text = a["text"] else {
          return result(FlutterError(code: "input", message: nil, details: nil))
        }
        self.speech.stopSpeaking(at: .immediate)
        // Heard with the mute switch on, as well: the user has asked for it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        self.ids[ObjectIdentifier(u)] = id
        self.speech.speak(u)
        result(nil)
      case "stop":
        self.speech.stopSpeaking(at: .immediate)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func over(_ u: AVSpeechUtterance) {
    guard let id = ids.removeValue(forKey: ObjectIdentifier(u)) else { return }
    channel.invokeMethod("done", arguments: id)
    if !speech.isSpeaking {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }
  func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { over(u) }
  func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { over(u) }
}
