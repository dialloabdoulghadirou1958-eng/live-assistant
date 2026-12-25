/// Result of probing/requesting microphone permission on Web browsers.
enum WebMicPermissionStatus {
  granted,
  deniedByPolicyOrUser,
  noDeviceFound,
  deviceBusy,
  unsupported,
}

/// Stub implementation of [WebAudioHelper] for non-web platforms and tests.
class WebAudioHelper {
  WebAudioHelper._();

  /// Returns `true` when running inside a cross-origin/embedded `<iframe>`.
  static bool get isEmbeddedInIframe => false;

  /// Checks/requests microphone permission directly via browser APIs on Web.
  static Future<WebMicPermissionStatus> requestMicPermission() async =>
      WebMicPermissionStatus.granted;

  /// Configures mobile browser audio session for simultaneous mic + speaker
  /// playback during a user gesture. No-op off the web.
  static void preparePlayAndRecord() {}

  /// Restores default browser audio session behavior when a session ends.
  static void resetAudioSession() {}
}
