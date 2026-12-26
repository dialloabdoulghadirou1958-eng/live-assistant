import 'dart:async';

import '../network_profile.dart';
import '../user_settings.dart';

/// Normalized state of the remote LiveKit agent (`lk.agent.state` attribute).
enum LiveKitAgentState {
  idle,
  initializing,
  listening,
  thinking,
  speaking,
}

/// Credentials returned by a LiveKit [TokenSource] (never logged).
class LiveKitTokenResult {
  const LiveKitTokenResult({
    required this.serverUrl,
    required this.participantToken,
    this.roomName,
    this.participantName,
  });

  final String serverUrl;
  final String participantToken;
  final String? roomName;
  final String? participantName;
}

/// Request sent to a LiveKit token endpoint or development token server.
class LiveKitSessionConnectRequest {
  const LiveKitSessionConnectRequest({
    required this.model,
    required this.voice,
    required this.language,
    required this.systemInstruction,
    required this.agentName,
    required this.tokenSourceMode,
    required this.tokenEndpointUrl,
    required this.devTokenServerId,
    required this.roomName,
    required this.participantIdentity,
    required this.participantName,
    required this.dataProfile,
    required this.speakerphoneEnabled,
    required this.useVoiceProcessing,
    this.enableMicrophone = true,
    this.agentDeployment,
  });

  final String model;
  final String voice;
  final String language;
  final String systemInstruction;
  final String agentName;
  final LiveKitTokenSourceMode tokenSourceMode;
  final String tokenEndpointUrl;
  final String devTokenServerId;
  final String roomName;
  final String participantIdentity;
  final String participantName;
  final NetworkDataProfile dataProfile;
  final bool speakerphoneEnabled;
  final bool useVoiceProcessing;
  final bool enableMicrophone;

  /// Optional LiveKit agent deployment target. Leave null/empty to target the
  /// existing `production` deployment on LiveKit Cloud.
  final String? agentDeployment;

  Map<String, dynamic> toAgentMetadataJson() => <String, dynamic>{
    'model': model,
    'voice': voice,
    'language': language,
    'instructions': systemInstruction,
  };
}

/// Observed WebRTC RTP & codec statistics from LiveKit `AudioSenderStats` and
/// `AudioReceiverStats` (never hardcoded).
class LiveKitRtpStatsSnapshot {
  const LiveKitRtpStatsSnapshot({
    this.bytesSent,
    this.bytesReceived,
    this.packetsSent,
    this.packetsReceived,
    this.packetsLost,
    this.jitterMs,
    this.roundTripTimeMs,
    this.negotiatedCodec,
    this.clockRateHz,
    this.channels,
    this.observedSendBitrateBps,
    this.observedRecvBitrateBps,
  });

  final int? bytesSent;
  final int? bytesReceived;
  final int? packetsSent;
  final int? packetsReceived;
  final int? packetsLost;
  final int? jitterMs;
  final int? roundTripTimeMs;
  final String? negotiatedCodec;
  final int? clockRateHz;
  final int? channels;
  final double? observedSendBitrateBps;
  final double? observedRecvBitrateBps;
}

/// Typed events emitted by [LiveKitRoomEngine] toward [LiveKitTransport].
sealed class LiveKitEngineEvent {
  const LiveKitEngineEvent();
}

class LiveKitRoomConnected extends LiveKitEngineEvent {
  const LiveKitRoomConnected();
}

class LiveKitRoomReconnecting extends LiveKitEngineEvent {
  const LiveKitRoomReconnecting({this.attempt, this.maxAttempts});

  final int? attempt;
  final int? maxAttempts;
}

class LiveKitRoomReconnected extends LiveKitEngineEvent {
  const LiveKitRoomReconnected();
}

class LiveKitRoomDisconnected extends LiveKitEngineEvent {
  const LiveKitRoomDisconnected({this.reason, this.isPermanent = false});

  final String? reason;
  final bool isPermanent;
}

class LiveKitMicPublished extends LiveKitEngineEvent {
  const LiveKitMicPublished();
}

class LiveKitRemoteAudioSubscribed extends LiveKitEngineEvent {
  const LiveKitRemoteAudioSubscribed();
}

class LiveKitRemoteAudioUnsubscribed extends LiveKitEngineEvent {
  const LiveKitRemoteAudioUnsubscribed();
}

class LiveKitAgentStateChanged extends LiveKitEngineEvent {
  const LiveKitAgentStateChanged(this.state);

  final LiveKitAgentState state;
}

class LiveKitSpeakingUpdated extends LiveKitEngineEvent {
  const LiveKitSpeakingUpdated({required this.isUser, required this.speaking});

  final bool isUser;
  final bool speaking;
}

class LiveKitTranscriptChunk extends LiveKitEngineEvent {
  const LiveKitTranscriptChunk({
    required this.segmentId,
    required this.isUser,
    required this.text,
    required this.isFinal,
    required this.isIncrementalAppend,
  });

  final String segmentId;
  final bool isUser;
  final String text;
  final bool isFinal;
  final bool isIncrementalAppend;
}

class LiveKitAgentErrorReceived extends LiveKitEngineEvent {
  const LiveKitAgentErrorReceived({required this.code, required this.message});

  final String code;
  final String message;
}

/// Abstract LiveKit room engine decoupling `livekit_client` native WebRTC calls
/// for unit testing session lifecycle, audio routing, stats, and teardown.
abstract class LiveKitRoomEngine {
  Stream<LiveKitEngineEvent> get events;

  Future<LiveKitTokenResult> fetchToken(LiveKitSessionConnectRequest request);

  Future<void> connect({
    required LiveKitTokenResult token,
    required LiveKitSessionConnectRequest request,
  });

  Future<void> setMicrophoneEnabled(bool enabled);

  Future<void> setSpeakerphoneOn(bool enabled);

  Future<void> sendText(String text);

  Future<LiveKitRtpStatsSnapshot?> collectRtpStats();

  Future<void> disconnect();

  Future<void> dispose();
}
