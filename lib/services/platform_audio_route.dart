import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native Android/iOS voice audio-routing bridge.
///
/// Forces loudspeaker (while respecting connected Bluetooth/wired headsets
/// when [preferSpeaker] is true) or earpiece ([preferSpeaker] == false) so
/// real-time voice conversations never get trapped on the quiet top call
/// earpiece by `MODE_IN_COMMUNICATION` or `AVAudioSessionCategoryPlayAndRecord`.
///
/// Safe no-op on Web, Desktop, and inside unit tests where no platform channel
/// handler is registered.
class PlatformAudioRoute {
  PlatformAudioRoute._();

  static const MethodChannel _channel = MethodChannel(
    'live_assistant/audio_route',
  );

  static bool get _isMobileNative =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> configureVoiceRoute({
    required bool preferSpeaker,
    bool preferBluetooth = true,
    bool requestFocus = true,
  }) async {
    if (!_isMobileNative) return;
    try {
      await _channel.invokeMethod<void>('configureVoiceRoute', <String, Object>{
        'preferSpeaker': preferSpeaker,
        'preferBluetooth': preferBluetooth,
        'requestFocus': requestFocus,
      });
    } on MissingPluginException {
      // Expected in widget/unit tests or unsupported embedders.
    } on PlatformException catch (e) {
      debugPrint('configureVoiceRoute failed: ${e.code}');
    }
  }

  static Future<void> clearVoiceRoute() async {
    if (!_isMobileNative) return;
    try {
      await _channel.invokeMethod<void>('clearVoiceRoute');
    } on MissingPluginException {
      // Ignore in tests.
    } on PlatformException catch (e) {
      debugPrint('clearVoiceRoute failed: ${e.code}');
    }
  }
}
