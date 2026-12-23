import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var audioRouteChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AudioRoutePlugin") {
      let channel = FlutterMethodChannel(
        name: "live_assistant/audio_route",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "configureVoiceRoute":
          let args = call.arguments as? [String: Any]
          let preferSpeaker = (args?["preferSpeaker"] as? Bool) ?? true
          let preferBluetooth = (args?["preferBluetooth"] as? Bool) ?? true
          self?.configureVoiceRoute(
            preferSpeaker: preferSpeaker,
            preferBluetooth: preferBluetooth
          )
          result(nil)
        case "clearVoiceRoute":
          self?.clearVoiceRoute()
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
      audioRouteChannel = channel
    }
  }

  private func configureVoiceRoute(preferSpeaker: Bool, preferBluetooth: Bool) {
    let session = AVAudioSession.sharedInstance()
    var options: AVAudioSession.CategoryOptions = [.allowAirPlay]
    if preferBluetooth {
      options.insert(.allowBluetooth)
      options.insert(.allowBluetoothA2DP)
    }
    if preferSpeaker {
      options.insert(.defaultToSpeaker)
    }
    let mode: AVAudioSession.Mode = preferSpeaker ? .videoChat : .voiceChat
    do {
      try session.setCategory(.playAndRecord, mode: mode, options: options)
      try session.setActive(true)
      let hasExternalRoute = session.currentRoute.outputs.contains { port in
        port.portType == .bluetoothHFP ||
          port.portType == .bluetoothA2DP ||
          port.portType == .bluetoothLE ||
          port.portType == .headphones ||
          port.portType == .airPlay
      }
      if preferSpeaker && !hasExternalRoute {
        try session.overrideOutputAudioPort(.speaker)
      } else {
        try session.overrideOutputAudioPort(.none)
      }
    } catch {
      NSLog("AudioRoute configureVoiceRoute error: %@", error.localizedDescription)
    }
  }

  private func clearVoiceRoute() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.overrideOutputAudioPort(.none)
      try session.setActive(false, options: .notifyOthersOnDeactivation)
    } catch {
      NSLog("AudioRoute clearVoiceRoute error: %@", error.localizedDescription)
    }
  }
}
