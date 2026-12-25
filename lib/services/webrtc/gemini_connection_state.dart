import 'package:flutter/foundation.dart';

import '../bandwidth_meter.dart';

/// Active transport used by the live session manager.
enum LiveTransportMode {
  /// Native WebRTC transport via Gemini Live Interactions API (`v1beta`).
  webrtc,

  /// Existing WebSocket transport (`BidiGenerateContent`).
  websocket,

  /// LiveKit Cloud WebRTC/Opus transport with official Google LiveKit Agent.
  livekit,
}

/// Lifecycle state of the embedded local backend or remote backend adapter.
enum BackendStatus { stopped, starting, ready, error }

/// Lifecycle state of the Live Interactions REST creation step.
enum InteractionStatus { idle, creating, active, completed, error }

/// Lifecycle state of the interaction-scoped ephemeral token (never exposes its
/// value).
enum TokenStatus { none, minting, valid, expired, revoked, error }

/// High-level phase of the WebRTC peer connection handshake and media stream.
enum WebRtcConnectionPhase {
  idle,
  initializing,
  creatingOffer,
  exchangingSdp,
  connecting,
  connected,
  reconnecting,
  closing,
  closed,
  failed,
}

/// Normalized ICE state for diagnostics UI.
enum IcePhase {
  idle,
  newState,
  checking,
  connected,
  completed,
  disconnected,
  failed,
  closed,
}

/// Normalized state of the `"events"` RTCDataChannel.
enum DataChannelPhase { idle, connecting, open, closing, closed }

/// Normalized state of local microphone or remote audio RTP track.
enum MediaTrackPhase { inactive, requesting, active, muted, ended, error }

/// Validated parameters required to create a Live Interactions session.
@immutable
class GeminiSessionRequest {
  const GeminiSessionRequest({
    required this.model,
    required this.systemInstruction,
    this.voice,
    this.languageCode,
    this.tokenTtl = const Duration(minutes: 15),
    this.store = false,
  });

  final String model;
  final String systemInstruction;
  final String? voice;
  final String? languageCode;
  final Duration tokenTtl;

  /// Live Interactions API requires `store: false`.
  final bool store;
}

/// Result of creating an interaction on `POST /v1beta/interactions`.
@immutable
class GeminiInteractionInfo {
  const GeminiInteractionInfo({
    required this.id,
    required this.model,
    required this.createdAt,
  });

  final String id;
  final String model;
  final DateTime createdAt;
}

/// Interaction-scoped ephemeral authentication token returned by the backend.
///
/// Security: [toString] is intentionally redacted so a token can never leak
/// into logs, assertions, or crash reports.
@immutable
class GeminiEphemeralToken {
  const GeminiEphemeralToken({
    required this.value,
    required this.interactionId,
    required this.expiresAt,
    this.resourceName,
  });

  /// Token string formatted as `auth_tokens/<64-hex>` (or backend equivalent).
  final String value;
  final String interactionId;
  final DateTime expiresAt;
  final String? resourceName;

  bool isExpiredAt(
    DateTime now, {
    Duration skew = const Duration(seconds: 30),
  }) {
    return now.isAfter(expiresAt.subtract(skew));
  }

  /// Extracts the bare token segment after `auth_tokens/` when calling DELETE.
  String get tokenSegment {
    final trimmed = value.trim();
    const prefix = 'auth_tokens/';
    if (trimmed.startsWith(prefix)) {
      return trimmed.substring(prefix.length);
    }
    return trimmed;
  }

  @override
  String toString() =>
      'GeminiEphemeralToken(interactionId: $interactionId, '
      'expiresAt: ${expiresAt.toIso8601String()}, value: [REDACTED])';
}

/// Complete handoff returned by [GeminiBackendClient.createSession] to the
/// WebRTC transport.
@immutable
class GeminiSessionBootstrap {
  const GeminiSessionBootstrap({
    required this.interaction,
    required this.token,
    this.iceServers = defaultIceServers,
    this.webrtcBaseUrl =
        'https://generativelanguage.googleapis.com/v1beta/interactions',
  });

  final GeminiInteractionInfo interaction;
  final GeminiEphemeralToken token;
  final List<Map<String, dynamic>> iceServers;
  final String webrtcBaseUrl;

  static const List<Map<String, dynamic>> defaultIceServers = [
    {
      'urls': ['stun:stun.l.google.com:19302'],
    },
  ];
}

/// Typed non-sensitive diagnostic event recorded for recent error display.
@immutable
class DiagnosticEvent {
  const DiagnosticEvent({
    required this.timestamp,
    required this.category,
    required this.message,
  });

  final DateTime timestamp;
  final String category;
  final String message;
}

/// Immutable, non-sensitive snapshot displayed in the Settings diagnostics
/// panel. Never holds API keys, raw tokens, SDP bodies, or transcript text.
@immutable
class GeminiDiagnosticsSnapshot {
  const GeminiDiagnosticsSnapshot({
    required this.transportMode,
    required this.backendKindLabel,
    required this.backendStatus,
    required this.interactionStatus,
    required this.tokenStatus,
    required this.tokenExpiresAt,
    required this.webrtcPhase,
    required this.icePhase,
    required this.dataChannelPhase,
    required this.micTrackPhase,
    required this.remoteAudioPhase,
    required this.reconnectCount,
    required this.sessionDuration,
    required this.backendStartMs,
    required this.interactionCreateMs,
    required this.tokenMintMs,
    required this.webrtcConnectMs,
    required this.timeToFirstAudioMs,
    required this.recentErrors,
    required this.lastError,
    this.bandwidth = BandwidthSnapshot.empty,
    this.audioJitterMs,
    this.packetsLost,
    this.packetsSent,
    this.packetsReceived,
    this.retransmittedPacketsSent,
    this.roundTripTimeMs,
    this.negotiatedCodec,
    this.adaptiveTierLabel,
    this.appliedAudioBitrateBps,
    this.networkProfileLabel,
    this.wsCompressionLabel,
    this.wsExtensionsNegotiated,
  });

  final LiveTransportMode transportMode;
  final String backendKindLabel;
  final BackendStatus backendStatus;
  final InteractionStatus interactionStatus;
  final TokenStatus tokenStatus;
  final DateTime? tokenExpiresAt;
  final WebRtcConnectionPhase webrtcPhase;
  final IcePhase icePhase;
  final DataChannelPhase dataChannelPhase;
  final MediaTrackPhase micTrackPhase;
  final MediaTrackPhase remoteAudioPhase;
  final int reconnectCount;
  final Duration sessionDuration;
  final int? backendStartMs;
  final int? interactionCreateMs;
  final int? tokenMintMs;
  final int? webrtcConnectMs;
  final int? timeToFirstAudioMs;
  final List<DiagnosticEvent> recentErrors;
  final String? lastError;
  final BandwidthSnapshot bandwidth;
  final int? audioJitterMs;
  final int? packetsLost;
  final int? packetsSent;
  final int? packetsReceived;
  final int? retransmittedPacketsSent;
  final int? roundTripTimeMs;
  final String? negotiatedCodec;
  final String? adaptiveTierLabel;
  final int? appliedAudioBitrateBps;
  final String? networkProfileLabel;
  final String? wsCompressionLabel;
  final String? wsExtensionsNegotiated;

  static const empty = GeminiDiagnosticsSnapshot(
    transportMode: LiveTransportMode.websocket,
    backendKindLabel: 'En mémoire (local)',
    backendStatus: BackendStatus.stopped,
    interactionStatus: InteractionStatus.idle,
    tokenStatus: TokenStatus.none,
    tokenExpiresAt: null,
    webrtcPhase: WebRtcConnectionPhase.idle,
    icePhase: IcePhase.idle,
    dataChannelPhase: DataChannelPhase.idle,
    micTrackPhase: MediaTrackPhase.inactive,
    remoteAudioPhase: MediaTrackPhase.inactive,
    reconnectCount: 0,
    sessionDuration: Duration.zero,
    backendStartMs: null,
    interactionCreateMs: null,
    tokenMintMs: null,
    webrtcConnectMs: null,
    timeToFirstAudioMs: null,
    recentErrors: [],
    lastError: null,
    bandwidth: BandwidthSnapshot.empty,
    audioJitterMs: null,
    packetsLost: null,
    packetsSent: null,
    packetsReceived: null,
    retransmittedPacketsSent: null,
    roundTripTimeMs: null,
    negotiatedCodec: null,
    adaptiveTierLabel: null,
    appliedAudioBitrateBps: null,
    networkProfileLabel: null,
    wsCompressionLabel: null,
    wsExtensionsNegotiated: null,
  );
}

final _authTokenPathRe = RegExp(r'auth_tokens/[A-Za-z0-9._\-]+');
final _googleApiKeyRe = RegExp(r'AIza[0-9A-Za-z_\-]{10,}');
final _querySecretRe = RegExp(r'([?&](?:key|auth_token|access_token)=)[^&\s]+');
final _bearerRe = RegExp(r'(Bearer\s+)[A-Za-z0-9._\-]+', caseSensitive: false);
final _apiKeyHeaderRe = RegExp(
  r'(x-goog-api-key\s*[:=]\s*)[^\s,;]+',
  caseSensitive: false,
);

/// Safe redaction helper ensuring API keys, bearer strings, header values, or
/// `auth_tokens/` values never appear in logs or diagnostic strings.
String sanitizeSensitiveMessage(String raw) {
  return raw
      .replaceAll(_authTokenPathRe, 'auth_tokens/[REDACTED]')
      .replaceAll(_googleApiKeyRe, '[KEY]')
      .replaceAllMapped(_querySecretRe, (m) => '${m.group(1)}[REDACTED]')
      .replaceAllMapped(_bearerRe, (m) => '${m.group(1)}[REDACTED]')
      .replaceAllMapped(_apiKeyHeaderRe, (m) => '${m.group(1)}[REDACTED]');
}
