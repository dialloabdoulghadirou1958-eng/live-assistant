import 'gemini_connection_state.dart';

/// Callbacks surfaced by a [GeminiWebRtcEngine] implementation to
/// [GeminiWebRTCTransport].
class GeminiWebRtcEngineCallbacks {
  const GeminiWebRtcEngineCallbacks({
    required this.onConnectionPhase,
    required this.onIcePhase,
    required this.onDataChannelPhase,
    required this.onMicTrackPhase,
    required this.onRemoteAudioPhase,
    required this.onDataChannelMessage,
    required this.onFirstRemoteAudio,
  });

  final void Function(WebRtcConnectionPhase phase) onConnectionPhase;
  final void Function(IcePhase phase) onIcePhase;
  final void Function(DataChannelPhase phase) onDataChannelPhase;
  final void Function(MediaTrackPhase phase) onMicTrackPhase;
  final void Function(MediaTrackPhase phase) onRemoteAudioPhase;
  final void Function(String message) onDataChannelMessage;
  final void Function() onFirstRemoteAudio;
}

/// Abstract WebRTC engine contract wrapping native `flutter_webrtc` APIs so
/// transport lifecycle, SDP signaling, DataChannel event parsing, and failure
/// recovery can be unit-tested cleanly without hardware media devices.
abstract interface class GeminiWebRtcEngine {
  /// Initializes the peer connection, ICE configuration, local microphone
  /// track, and `"events"` DataChannel, then returns the complete SDP offer
  /// (including gathered ICE candidates up to [iceGatheringTimeout]).
  Future<String> prepareOffer({
    required List<Map<String, dynamic>> iceServers,
    required GeminiWebRtcEngineCallbacks callbacks,
    Duration iceGatheringTimeout = const Duration(seconds: 4),
  });

  /// Applies the remote SDP answer returned by `/v1beta/interactions/{id}:webrtc`.
  Future<void> applyAnswer(String sdpAnswer);

  /// Sends a JSON-encoded event string over the `"events"` DataChannel.
  Future<void> sendEvent(String jsonPayload);

  /// Mutes or unmutes the local microphone RTP track without tearing down the
  /// peer connection.
  Future<void> setMicrophoneEnabled(bool enabled);

  /// Switches audio output between speakerphone and earpiece (Android/iOS).
  Future<void> setSpeakerphoneOn(bool enabled);

  /// Releases local tracks, remote tracks, DataChannel, and PeerConnection.
  Future<void> close();
}
