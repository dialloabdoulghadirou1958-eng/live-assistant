/// Stub implementation of [WebAudioHelper] for non-web platforms and tests.
class WebAudioHelper {
  WebAudioHelper._();

  /// Configures mobile browser audio session for simultaneous mic + speaker
  /// playback during a user gesture. No-op off the web.
  static void preparePlayAndRecord() {}

  /// Restores default browser audio session behavior when a session ends.
  static void resetAudioSession() {}
}
