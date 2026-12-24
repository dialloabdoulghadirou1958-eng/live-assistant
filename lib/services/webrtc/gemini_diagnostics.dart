import 'package:flutter/foundation.dart';

import '../bandwidth_meter.dart';
import 'gemini_connection_state.dart';

/// Observable non-sensitive diagnostics store for the embedded backend and
/// WebRTC transport. Keeps at most [_maxRecentErrors] sanitized error entries.
class GeminiDiagnostics extends ChangeNotifier {
  static const int _maxRecentErrors = 5;

  LiveTransportMode _transportMode = LiveTransportMode.websocket;
  String _backendKindLabel = 'En mémoire (local)';
  BackendStatus _backendStatus = BackendStatus.stopped;
  InteractionStatus _interactionStatus = InteractionStatus.idle;
  TokenStatus _tokenStatus = TokenStatus.none;
  DateTime? _tokenExpiresAt;
  WebRtcConnectionPhase _webrtcPhase = WebRtcConnectionPhase.idle;
  IcePhase _icePhase = IcePhase.idle;
  DataChannelPhase _dataChannelPhase = DataChannelPhase.idle;
  MediaTrackPhase _micTrackPhase = MediaTrackPhase.inactive;
  MediaTrackPhase _remoteAudioPhase = MediaTrackPhase.inactive;
  int _reconnectCount = 0;
  DateTime? _sessionStartedAt;
  int? _backendStartMs;
  int? _interactionCreateMs;
  int? _tokenMintMs;
  int? _webrtcConnectMs;
  int? _timeToFirstAudioMs;
  BandwidthSnapshot _bandwidth = BandwidthSnapshot.empty;
  int? _audioJitterMs;
  int? _packetsLost;
  int? _packetsSent;
  int? _packetsReceived;
  int? _retransmittedPacketsSent;
  int? _roundTripTimeMs;
  String? _negotiatedCodec;
  String? _adaptiveTierLabel;
  int? _appliedAudioBitrateBps;
  String? _networkProfileLabel;
  String? _wsCompressionLabel;
  String? _wsExtensionsNegotiated;
  final List<DiagnosticEvent> _recentErrors = [];
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  GeminiDiagnosticsSnapshot get snapshot => GeminiDiagnosticsSnapshot(
    transportMode: _transportMode,
    backendKindLabel: _backendKindLabel,
    backendStatus: _backendStatus,
    interactionStatus: _interactionStatus,
    tokenStatus: _tokenStatus,
    tokenExpiresAt: _tokenExpiresAt,
    webrtcPhase: _webrtcPhase,
    icePhase: _icePhase,
    dataChannelPhase: _dataChannelPhase,
    micTrackPhase: _micTrackPhase,
    remoteAudioPhase: _remoteAudioPhase,
    reconnectCount: _reconnectCount,
    sessionDuration: _sessionStartedAt == null
        ? Duration.zero
        : DateTime.now().difference(_sessionStartedAt!),
    backendStartMs: _backendStartMs,
    interactionCreateMs: _interactionCreateMs,
    tokenMintMs: _tokenMintMs,
    webrtcConnectMs: _webrtcConnectMs,
    timeToFirstAudioMs: _timeToFirstAudioMs,
    recentErrors: List.unmodifiable(_recentErrors),
    lastError: _recentErrors.isEmpty ? null : _recentErrors.last.message,
    bandwidth: _bandwidth,
    audioJitterMs: _audioJitterMs,
    packetsLost: _packetsLost,
    packetsSent: _packetsSent,
    packetsReceived: _packetsReceived,
    retransmittedPacketsSent: _retransmittedPacketsSent,
    roundTripTimeMs: _roundTripTimeMs,
    negotiatedCodec: _negotiatedCodec,
    adaptiveTierLabel: _adaptiveTierLabel,
    appliedAudioBitrateBps: _appliedAudioBitrateBps,
    networkProfileLabel: _networkProfileLabel,
    wsCompressionLabel: _wsCompressionLabel,
    wsExtensionsNegotiated: _wsExtensionsNegotiated,
  );

  void setTransportMode(LiveTransportMode mode) {
    if (_transportMode == mode) return;
    _transportMode = mode;
    _notify();
  }

  void setBackendKind(String label) {
    if (_backendKindLabel == label) return;
    _backendKindLabel = label;
    _notify();
  }

  void setBackendStatus(BackendStatus status, {int? startMs}) {
    final changed = _backendStatus != status || startMs != null;
    _backendStatus = status;
    if (startMs != null) _backendStartMs = startMs;
    if (changed) _notify();
  }

  void setInteractionStatus(InteractionStatus status, {int? latencyMs}) {
    final changed = _interactionStatus != status || latencyMs != null;
    _interactionStatus = status;
    if (latencyMs != null) _interactionCreateMs = latencyMs;
    if (changed) _notify();
  }

  void setTokenStatus(
    TokenStatus status, {
    DateTime? expiresAt,
    int? latencyMs,
  }) {
    _tokenStatus = status;
    if (expiresAt != null) {
      _tokenExpiresAt = expiresAt;
    } else if (status == TokenStatus.none || status == TokenStatus.revoked) {
      _tokenExpiresAt = null;
    }
    if (latencyMs != null) _tokenMintMs = latencyMs;
    _notify();
  }

  void setWebRtcPhase(WebRtcConnectionPhase phase, {int? connectMs}) {
    final changed = _webrtcPhase != phase || connectMs != null;
    _webrtcPhase = phase;
    if (connectMs != null) _webrtcConnectMs = connectMs;
    if (phase == WebRtcConnectionPhase.connected && _sessionStartedAt == null) {
      _sessionStartedAt = DateTime.now();
    } else if (phase == WebRtcConnectionPhase.closed ||
        phase == WebRtcConnectionPhase.idle ||
        phase == WebRtcConnectionPhase.failed) {
      _sessionStartedAt = null;
    }
    if (changed) _notify();
  }

  void setIcePhase(IcePhase phase) {
    if (_icePhase == phase) return;
    _icePhase = phase;
    _notify();
  }

  void setDataChannelPhase(DataChannelPhase phase) {
    if (_dataChannelPhase == phase) return;
    _dataChannelPhase = phase;
    _notify();
  }

  void setMicTrackPhase(MediaTrackPhase phase) {
    if (_micTrackPhase == phase) return;
    _micTrackPhase = phase;
    _notify();
  }

  void setRemoteAudioPhase(MediaTrackPhase phase) {
    if (_remoteAudioPhase == phase) return;
    _remoteAudioPhase = phase;
    _notify();
  }

  void recordTimeToFirstAudio(int ms) {
    if (_timeToFirstAudioMs != null) return;
    _timeToFirstAudioMs = ms;
    _notify();
  }

  void incrementReconnects() {
    _reconnectCount++;
    _notify();
  }

  void setNetworkProfileLabel(String label) {
    if (_networkProfileLabel == label) return;
    _networkProfileLabel = label;
    _notify();
  }

  void setWsCompressionStatus({
    required String policyLabel,
    String? negotiatedExtensions,
  }) {
    final changed =
        _wsCompressionLabel != policyLabel ||
        (negotiatedExtensions != null &&
            _wsExtensionsNegotiated != negotiatedExtensions);
    _wsCompressionLabel = policyLabel;
    if (negotiatedExtensions != null) {
      _wsExtensionsNegotiated = negotiatedExtensions;
    }
    if (changed) _notify();
  }

  /// Marks the active session start timestamp (used for WebSocket mode where
  /// WebRTC connection phase transitions do not fire).
  void markSessionStarted() {
    if (_sessionStartedAt != null) return;
    _sessionStartedAt = DateTime.now();
    _notify();
  }

  /// Clears the active session start timestamp when a session ends cleanly.
  void markSessionEnded() {
    if (_sessionStartedAt == null) return;
    _sessionStartedAt = null;
    _notify();
  }

  void setBandwidth(
    BandwidthSnapshot snapshot, {
    int? audioJitterMs,
    int? packetsLost,
    int? packetsSent,
    int? packetsReceived,
    int? retransmittedPacketsSent,
    int? roundTripTimeMs,
    String? negotiatedCodec,
    String? adaptiveTierLabel,
    int? appliedAudioBitrateBps,
  }) {
    final changed =
        _bandwidth != snapshot ||
        _audioJitterMs != audioJitterMs ||
        _packetsLost != packetsLost ||
        _packetsSent != packetsSent ||
        _packetsReceived != packetsReceived ||
        _retransmittedPacketsSent != retransmittedPacketsSent ||
        _roundTripTimeMs != roundTripTimeMs ||
        _negotiatedCodec != negotiatedCodec ||
        _adaptiveTierLabel != adaptiveTierLabel ||
        _appliedAudioBitrateBps != appliedAudioBitrateBps;
    if (!changed) return;
    _bandwidth = snapshot;
    _audioJitterMs = audioJitterMs;
    _packetsLost = packetsLost;
    _packetsSent = packetsSent;
    _packetsReceived = packetsReceived;
    _retransmittedPacketsSent = retransmittedPacketsSent;
    _roundTripTimeMs = roundTripTimeMs;
    _negotiatedCodec = negotiatedCodec;
    _adaptiveTierLabel = adaptiveTierLabel;
    _appliedAudioBitrateBps = appliedAudioBitrateBps;
    _notify();
  }

  void recordError(String category, String message) {
    final safe = sanitizeSensitiveMessage(message).trim();
    if (safe.isEmpty) return;
    _recentErrors.add(
      DiagnosticEvent(
        timestamp: DateTime.now(),
        category: category,
        message: safe,
      ),
    );
    while (_recentErrors.length > _maxRecentErrors) {
      _recentErrors.removeAt(0);
    }
    _notify();
  }

  void resetSessionMetrics() {
    _interactionStatus = InteractionStatus.idle;
    _tokenStatus = TokenStatus.none;
    _tokenExpiresAt = null;
    _webrtcPhase = WebRtcConnectionPhase.idle;
    _icePhase = IcePhase.idle;
    _dataChannelPhase = DataChannelPhase.idle;
    _micTrackPhase = MediaTrackPhase.inactive;
    _remoteAudioPhase = MediaTrackPhase.inactive;
    _reconnectCount = 0;
    _sessionStartedAt = null;
    _interactionCreateMs = null;
    _tokenMintMs = null;
    _webrtcConnectMs = null;
    _timeToFirstAudioMs = null;
    _bandwidth = BandwidthSnapshot.empty;
    _audioJitterMs = null;
    _packetsLost = null;
    _packetsSent = null;
    _packetsReceived = null;
    _retransmittedPacketsSent = null;
    _roundTripTimeMs = null;
    _negotiatedCodec = null;
    _adaptiveTierLabel = null;
    _appliedAudioBitrateBps = null;
    _wsExtensionsNegotiated = null;
    _notify();
  }

  void clearErrors() {
    if (_recentErrors.isEmpty) return;
    _recentErrors.clear();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
