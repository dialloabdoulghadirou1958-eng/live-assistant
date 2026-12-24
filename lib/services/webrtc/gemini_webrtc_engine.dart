import '../network_profile.dart';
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

/// Cumulative RTP audio statistics returned by native WebRTC `getStats()`.
class WebRtcMediaStats {
  const WebRtcMediaStats({
    required this.bytesSent,
    required this.bytesReceived,
    this.packetsSent,
    this.packetsReceived,
    this.packetsLost,
    this.retransmittedPacketsSent,
    this.jitterMs,
    this.roundTripTimeMs,
    this.codecMimeType,
    this.codecClockRate,
    this.codecChannels,
    this.codecSdpFmtpLine,
    this.targetBitrateBps,
  });

  final int bytesSent;
  final int bytesReceived;
  final int? packetsSent;
  final int? packetsReceived;
  final int? packetsLost;
  final int? retransmittedPacketsSent;
  final double? jitterMs;
  final double? roundTripTimeMs;
  final String? codecMimeType;
  final int? codecClockRate;
  final int? codecChannels;
  final String? codecSdpFmtpLine;
  final int? targetBitrateBps;

  String? get formattedCodec {
    final mime = codecMimeType?.trim();
    if (mime == null || mime.isEmpty) return null;
    final shortName = mime.contains('/') ? mime.split('/').last : mime;
    final rate = codecClockRate != null ? ' ${codecClockRate! ~/ 1000} kHz' : '';
    final ch = codecChannels != null ? '/$codecChannels' : '';
    final dtx =
        codecSdpFmtpLine != null &&
            RegExp(r'(?:^|;)\s*usedtx=1(?:;|$)').hasMatch(codecSdpFmtpLine!)
        ? ' · DTX'
        : '';
    return '$shortName$rate$ch$dtx';
  }
}

/// Abstract WebRTC engine contract wrapping native `flutter_webrtc` APIs so
/// transport lifecycle, SDP signaling, DataChannel event parsing, and failure
/// recovery can be unit-tested cleanly without hardware media devices.
abstract interface class GeminiWebRtcEngine {
  /// Initializes the peer connection, ICE configuration, local microphone
  /// track, and `"events"` DataChannel, then returns the complete SDP offer
  /// (including gathered ICE candidates up to [iceGatheringTimeout]).
  ///
  /// When [opusConfig] is provided, Opus SDP parameters (`usedtx`,
  /// `maxaveragebitrate`, `useinbandfec`, `stereo=0`, optional `ptime`) are
  /// negotiated once before `setLocalDescription` whenever Opus is offered.
  Future<String> prepareOffer({
    required List<Map<String, dynamic>> iceServers,
    required GeminiWebRtcEngineCallbacks callbacks,
    Duration iceGatheringTimeout = const Duration(seconds: 4),
    bool preferSpeaker = true,
    OpusTuningConfig? opusConfig,
  });

  /// Applies the remote SDP answer returned by `/v1beta/interactions/{id}:webrtc`.
  Future<void> applyAnswer(String sdpAnswer);

  /// Sends a JSON-encoded event string over the `"events"` DataChannel.
  Future<void> sendEvent(String jsonPayload);

  /// Mutes or unmutes the local microphone RTP track without tearing down the
  /// peer connection.
  Future<void> setMicrophoneEnabled(bool enabled);

  /// Adjusts outgoing audio `RTCRtpEncoding.maxBitrate` dynamically via
  /// `RTCRtpSender.setParameters()` without altering SDP post-establishment.
  /// Returns `true` when the platform accepted the update.
  Future<bool> setMaxAudioBitrate(int maxBitrateBps);

  /// Switches audio output between speakerphone and earpiece (Android/iOS).
  Future<void> setSpeakerphoneOn(bool enabled);

  /// Reads cumulative RTP audio byte counts and quality metrics when active.
  Future<WebRtcMediaStats?> getMediaStats();

  /// Releases local tracks, remote tracks, DataChannel, and PeerConnection.
  Future<void> close();
}
