import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:gemini_live/gemini_live.dart' show LiveTranscriptItem;

import '../bandwidth_meter.dart';
import '../network_profile.dart';
import '../user_settings.dart';
import '../webrtc/gemini_connection_state.dart';
import '../webrtc/gemini_diagnostics.dart';
import 'livekit_model_catalog.dart';
import 'livekit_room_engine.dart';

/// Orchestrates LiveKit Cloud audio/session state, diagnostics, RTP bandwidth
/// measurement, interruption pulses, reconnection tracking, and transcript items.
class LiveKitTransport extends ChangeNotifier {
  LiveKitTransport({
    required LiveKitRoomEngine engine,
    required GeminiDiagnostics diagnostics,
    void Function(String message)? onFatalError,
    void Function()? onInterruption,
    DateTime Function()? clock,
  }) : this._internal(engine, diagnostics, onFatalError, onInterruption, clock);

  LiveKitTransport._internal(
    this._engine,
    this._diagnostics,
    this._onFatalError,
    this._onInterruption,
    DateTime Function()? clock,
  ) : _clock = clock ?? DateTime.now;

  final LiveKitRoomEngine _engine;
  final GeminiDiagnostics _diagnostics;
  final void Function(String message)? _onFatalError;
  final void Function()? _onInterruption;
  final DateTime Function() _clock;

  final BandwidthMeter _bandwidth = BandwidthMeter(isEstimated: false);
  final List<LiveTranscriptItem> _transcripts = <LiveTranscriptItem>[];
  final Map<String, int> _segmentIndices = <String, int>{};

  StreamSubscription<LiveKitEngineEvent>? _eventsSub;
  Timer? _statsTimer;
  Timer? _agentJoinTimeout;
  Timer? _transcriptNotifyTimer;

  bool _isConnected = false;
  bool _isReconnecting = false;
  bool _statsInFlight = false;
  bool _userSpeaking = false;
  int _reconnectAttempt = 0;
  LiveKitAgentState _agentState = LiveKitAgentState.idle;
  bool _disposed = false;
  int _connectionEpoch = 0;
  DateTime? _connectStartedAt;
  bool _firstAudioRecorded = false;
  int? _lastRawBytesSent;
  int? _lastRawBytesReceived;
  NetworkDataProfile _dataProfile = NetworkDataProfile.balanced;

  bool get isConnected => _isConnected;
  bool get isReconnecting => _isReconnecting;
  int get reconnectAttempt => _reconnectAttempt;
  LiveKitAgentState get agentState => _agentState;
  bool get isModelSpeaking => _agentState == LiveKitAgentState.speaking;
  List<LiveTranscriptItem> get transcripts => List.unmodifiable(_transcripts);

  Future<String?> connect({
    required String model,
    required String voice,
    required String language,
    required String systemInstruction,
    required String agentName,
    required LiveKitTokenSourceMode tokenSourceMode,
    required String tokenEndpointUrl,
    required String devTokenServerId,
    required NetworkDataProfile dataProfile,
    required bool speakerphoneEnabled,
    required bool useVoiceProcessing,
    bool enableMicrophone = true,
    Duration agentTimeout = const Duration(seconds: 20),
  }) async {
    try {
      LiveKitModelCatalog.validateOrThrow(model);
    } on ArgumentError catch (e) {
      final msg = sanitizeSensitiveMessage(e.message.toString());
      _diagnostics.recordError('livekit', msg);
      return msg;
    }

    final validationError = _validateTokenConfig(
      tokenSourceMode: tokenSourceMode,
      tokenEndpointUrl: tokenEndpointUrl,
      devTokenServerId: devTokenServerId,
    );
    if (validationError != null) {
      _diagnostics.recordError('livekit', validationError);
      return validationError;
    }

    await disconnect();
    if (_disposed) return 'Transport arrêté.';

    final epoch = ++_connectionEpoch;
    _dataProfile = dataProfile;
    _firstAudioRecorded = false;
    _lastRawBytesSent = null;
    _lastRawBytesReceived = null;
    _bandwidth.reset();
    _agentState = LiveKitAgentState.initializing;
    _isConnected = false;
    _isReconnecting = false;
    _reconnectAttempt = 0;
    _connectStartedAt = _clock();

    _diagnostics.resetSessionMetrics();
    _diagnostics.setTransportMode(LiveTransportMode.livekit);
    _diagnostics.setBackendKind('LiveKit Cloud · Development Token Server');
    _diagnostics.setBackendStatus(BackendStatus.ready);
    _diagnostics.setInteractionStatus(InteractionStatus.creating);
    _diagnostics.setTokenStatus(TokenStatus.minting);
    _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.connecting);
    _diagnostics.setMicTrackPhase(
      enableMicrophone ? MediaTrackPhase.requesting : MediaTrackPhase.inactive,
    );
    _diagnostics.setNetworkProfileLabel(dataProfile.label);

    final suffix = _generateUniqueSessionSuffix();
    final identityPrefix = kIsWeb ? 'web-user' : 'android-user';
    final request = LiveKitSessionConnectRequest(
      model: model.trim(),
      voice: voice,
      language: language,
      systemInstruction: systemInstruction,
      agentName: agentName.trim().isEmpty
          ? LiveKitModelCatalog.defaultAgentName
          : agentName.trim(),
      tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
      tokenEndpointUrl: '',
      devTokenServerId: devTokenServerId.trim(),
      roomName: 'live-assistant-$suffix',
      participantIdentity: '$identityPrefix-$suffix',
      participantName: 'Utilisateur',
      dataProfile: dataProfile,
      speakerphoneEnabled: speakerphoneEnabled,
      useVoiceProcessing: useVoiceProcessing,
      enableMicrophone: enableMicrophone,
      // Leave null to target LiveKit Cloud's existing production deployment.
      agentDeployment: null,
    );

    _eventsSub = _engine.events.listen(_handleEngineEvent);

    try {
      final tokenStarted = _clock();
      final token = await _engine.fetchToken(request);
      if (epoch != _connectionEpoch || _disposed) {
        await disconnect();
        return null;
      }
      final tokenMs = _clock().difference(tokenStarted).inMilliseconds;
      _diagnostics.setTokenStatus(TokenStatus.valid, latencyMs: tokenMs);

      await _engine.connect(token: token, request: request);
      if (epoch != _connectionEpoch || _disposed) {
        await disconnect();
        return null;
      }

      final connectMs = _clock().difference(_connectStartedAt!).inMilliseconds;
      _diagnostics.setInteractionStatus(InteractionStatus.active);
      _diagnostics.setWebRtcPhase(
        WebRtcConnectionPhase.connected,
        connectMs: connectMs,
      );
      _diagnostics.setMicTrackPhase(
        enableMicrophone ? MediaTrackPhase.active : MediaTrackPhase.inactive,
      );
      _isConnected = true;
      _isReconnecting = false;
      _startStatsPolling();
      _startAgentJoinTimeout(epoch, agentTimeout);
      notifyListeners();
      return null;
    } on TimeoutException {
      if (epoch != _connectionEpoch || _disposed) return null;
      const msg =
          'Délai dépassé lors de la connexion à LiveKit Cloud. Vérifiez le réseau et le serveur de jetons.';
      _failConnection(msg);
      return msg;
    } catch (e) {
      if (epoch != _connectionEpoch || _disposed) return null;
      final safe = sanitizeSensitiveMessage(e.toString());
      final msg =
          'Connexion LiveKit Cloud impossible : ${safe.isEmpty ? e.runtimeType : safe}';
      _failConnection(msg);
      return msg;
    }
  }

  static final Random _secureRandom = _createSecureRandom();

  static Random _createSecureRandom() {
    try {
      return Random.secure();
    } on UnsupportedError {
      return Random();
    }
  }

  String _generateUniqueSessionSuffix() {
    final ts = _clock().microsecondsSinceEpoch.toRadixString(36);
    final rand = List<int>.generate(4, (_) => _secureRandom.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return '$ts-$rand';
  }

  String? _validateTokenConfig({
    required LiveKitTokenSourceMode tokenSourceMode,
    required String tokenEndpointUrl,
    required String devTokenServerId,
  }) {
    if (devTokenServerId.trim().isEmpty) {
      return 'Renseignez l’ID du LiveKit Development Token Server dans les paramètres.';
    }
    return null;
  }

  void _failConnection(String msg) {
    _isConnected = false;
    _isReconnecting = false;
    _agentState = LiveKitAgentState.idle;
    _diagnostics.setTokenStatus(TokenStatus.error);
    _diagnostics.setInteractionStatus(InteractionStatus.error);
    _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.failed);
    _diagnostics.recordError('livekit', msg);
    unawaited(disconnect());
    notifyListeners();
  }

  void _startAgentJoinTimeout(int epoch, Duration timeout) {
    _agentJoinTimeout?.cancel();
    _agentJoinTimeout = Timer(timeout, () {
      if (epoch != _connectionEpoch ||
          _disposed ||
          !_isConnected ||
          _agentState != LiveKitAgentState.initializing) {
        return;
      }
      const msg =
          'Aucun agent LiveKit actif n’a rejoint la session. Vérifiez que l’agent est démarré ou déployé sur LiveKit Cloud.';
      _diagnostics.recordError('livekit', msg);
      unawaited(disconnect());
      _onFatalError?.call(msg);
    });
  }

  void _handleEngineEvent(LiveKitEngineEvent event) {
    if (_disposed) return;

    switch (event) {
      case LiveKitRoomConnected():
        _isConnected = true;
        _isReconnecting = false;
        _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.connected);
        notifyListeners();
      case LiveKitMicPublished():
        _diagnostics.setMicTrackPhase(MediaTrackPhase.active);
        notifyListeners();
      case LiveKitRemoteAudioSubscribed():
        _agentJoinTimeout?.cancel();
        _diagnostics.setRemoteAudioPhase(MediaTrackPhase.active);
        if (_agentState == LiveKitAgentState.initializing) {
          _agentState = LiveKitAgentState.listening;
        }
        notifyListeners();
      case LiveKitRemoteAudioUnsubscribed():
        _diagnostics.setRemoteAudioPhase(MediaTrackPhase.inactive);
        notifyListeners();
      case LiveKitAgentStateChanged(:final state):
        _agentJoinTimeout?.cancel();
        final prevState = _agentState;
        _agentState = state;
        if (state == LiveKitAgentState.speaking) {
          _recordFirstAudioIfNeeded();
        }
        if (prevState == LiveKitAgentState.speaking &&
            state == LiveKitAgentState.listening &&
            _userSpeaking) {
          _onInterruption?.call();
        }
        _flushTranscriptNotify();
      case LiveKitSpeakingUpdated(:final isUser, :final speaking):
        if (isUser) {
          final started = !_userSpeaking && speaking;
          _userSpeaking = speaking;
          if (started && _agentState == LiveKitAgentState.speaking) {
            _onInterruption?.call();
          }
        } else if (speaking) {
          _recordFirstAudioIfNeeded();
          if (_agentState != LiveKitAgentState.speaking) {
            _agentState = LiveKitAgentState.speaking;
            _flushTranscriptNotify();
          }
        }
      case LiveKitTranscriptChunk(
        :final segmentId,
        :final isUser,
        :final text,
        :final isFinal,
        :final isIncrementalAppend,
      ):
        _upsertTranscript(
          segmentId: segmentId,
          isUser: isUser,
          text: text,
          isIncrementalAppend: isIncrementalAppend,
        );
        if (isFinal) {
          _flushTranscriptNotify();
        } else {
          _scheduleTranscriptNotify();
        }
      case LiveKitRoomReconnecting(:final attempt):
        _isReconnecting = true;
        _reconnectAttempt = attempt ?? (_reconnectAttempt + 1);
        _diagnostics.incrementReconnects();
        _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.reconnecting);
        _diagnostics.recordError(
          'livekit',
          'Reconnexion LiveKit (tentative $_reconnectAttempt)…',
        );
        notifyListeners();
      case LiveKitRoomReconnected():
        _isConnected = true;
        _isReconnecting = false;
        _reconnectAttempt = 0;
        _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.connected);
        notifyListeners();
      case LiveKitRoomDisconnected(:final reason, :final isPermanent):
        _agentJoinTimeout?.cancel();
        _stopStatsPolling();
        _isConnected = false;
        _isReconnecting = false;
        _agentState = LiveKitAgentState.idle;
        _diagnostics.setMicTrackPhase(MediaTrackPhase.inactive);
        _diagnostics.setRemoteAudioPhase(MediaTrackPhase.inactive);
        _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.closed);
        if (isPermanent ||
            (reason != null &&
                reason != 'clientInitiated' &&
                reason != 'roomClosed')) {
          final msg =
              'Session LiveKit interrompue (${sanitizeSensitiveMessage(reason ?? "déconnexion")}).';
          _diagnostics.recordError('livekit', msg);
          _onFatalError?.call(msg);
        } else {
          notifyListeners();
        }
      case LiveKitAgentErrorReceived(:final code, :final message):
        _agentJoinTimeout?.cancel();
        final formatted = '$message ($code)';
        _diagnostics.recordError('agent', formatted);
        unawaited(disconnect());
        _onFatalError?.call(formatted);
    }
  }

  void _recordFirstAudioIfNeeded() {
    if (_firstAudioRecorded || _connectStartedAt == null) return;
    _firstAudioRecorded = true;
    final ttfaMs = _clock().difference(_connectStartedAt!).inMilliseconds;
    _diagnostics.recordTimeToFirstAudio(ttfaMs);
  }

  void _upsertTranscript({
    required String segmentId,
    required bool isUser,
    required String text,
    required bool isIncrementalAppend,
  }) {
    final clean = text;
    if (clean.isEmpty) return;
    final key = '${isUser ? "u" : "a"}:$segmentId';
    final existingIdx = _segmentIndices[key];
    final role = isUser ? 'user' : 'model';
    if (existingIdx != null && existingIdx < _transcripts.length) {
      final prev = _transcripts[existingIdx];
      _transcripts[existingIdx] = LiveTranscriptItem(
        role: role,
        text: isIncrementalAppend ? '${prev.text}$clean' : clean,
        timestamp: prev.timestamp,
      );
      return;
    }
    _segmentIndices[key] = _transcripts.length;
    _transcripts.add(
      LiveTranscriptItem(
        role: role,
        text: clean,
        timestamp: _clock(),
      ),
    );
  }

  Future<bool> sendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || !_isConnected) return false;
    try {
      await _engine.sendText(trimmed);
      _bandwidth.recordControlSent(utf8.encode(trimmed).length);
      _transcripts.add(
        LiveTranscriptItem(
          role: 'user',
          text: trimmed,
          timestamp: _clock(),
        ),
      );
      _flushTranscriptNotify();
      return true;
    } catch (e) {
      final safe = sanitizeSensitiveMessage(e.toString());
      _diagnostics.recordError('livekit', 'Échec envoi texte : $safe');
      return false;
    }
  }

  Future<void> setSpeakerphoneOn(bool enabled) async {
    await _engine.setSpeakerphoneOn(enabled);
  }

  Future<void> setDataProfile(NetworkDataProfile profile) async {
    _dataProfile = profile;
    _diagnostics.setNetworkProfileLabel(profile.label);
  }

  void _startStatsPolling() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_pollStatsOnce());
    });
  }

  void _scheduleTranscriptNotify() {
    if (_disposed || _transcriptNotifyTimer != null) return;
    _transcriptNotifyTimer = Timer(const Duration(milliseconds: 60), () {
      _transcriptNotifyTimer = null;
      if (!_disposed) {
        notifyListeners();
      }
    });
  }

  void _flushTranscriptNotify() {
    _transcriptNotifyTimer?.cancel();
    _transcriptNotifyTimer = null;
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _stopStatsPolling() {
    _statsTimer?.cancel();
    _statsTimer = null;
    _statsInFlight = false;
  }

  Future<void> _pollStatsOnce() async {
    if (_statsInFlight || _disposed || !_isConnected) return;
    _statsInFlight = true;
    try {
      final stats = await _engine.collectRtpStats();
      if (stats == null || _disposed || !_isConnected) return;

      if (stats.bytesSent != null) {
        final delta = _lastRawBytesSent == null
            ? stats.bytesSent!
            : (stats.bytesSent! - _lastRawBytesSent!).clamp(0, 1 << 30);
        _lastRawBytesSent = stats.bytesSent;
        if (delta > 0) _bandwidth.recordSent(delta);
      }
      if (stats.bytesReceived != null) {
        final delta = _lastRawBytesReceived == null
            ? stats.bytesReceived!
            : (stats.bytesReceived! - _lastRawBytesReceived!).clamp(0, 1 << 30);
        _lastRawBytesReceived = stats.bytesReceived;
        if (delta > 0) _bandwidth.recordReceived(delta);
      }

      final snapshot = _bandwidth.sample();
      final codecLabel = stats.negotiatedCodec == null
          ? null
          : '${stats.negotiatedCodec}'
                '${stats.clockRateHz != null ? " @ ${stats.clockRateHz! ~/ 1000} kHz" : ""}';
      _diagnostics.setBandwidth(
        snapshot,
        audioJitterMs: stats.jitterMs,
        packetsLost: stats.packetsLost,
        packetsSent: stats.packetsSent,
        packetsReceived: stats.packetsReceived,
        roundTripTimeMs: stats.roundTripTimeMs,
        negotiatedCodec: codecLabel,
        adaptiveTierLabel: _dataProfile.opusConfig.useDtx
            ? 'Opus DTX (${_dataProfile.label})'
            : 'Opus continu (${_dataProfile.label})',
        appliedAudioBitrateBps: _dataProfile.opusConfig.maxAverageBitrateBps,
      );
    } finally {
      _statsInFlight = false;
    }
  }

  void clearTranscripts() {
    if (_transcripts.isEmpty) return;
    _transcripts.clear();
    _segmentIndices.clear();
    _flushTranscriptNotify();
  }

  Future<void> disconnect() async {
    _connectionEpoch++;
    _agentJoinTimeout?.cancel();
    _agentJoinTimeout = null;
    _transcriptNotifyTimer?.cancel();
    _transcriptNotifyTimer = null;
    _stopStatsPolling();
    await _eventsSub?.cancel();
    _eventsSub = null;
    await _engine.disconnect();
    _isConnected = false;
    _isReconnecting = false;
    _userSpeaking = false;
    _reconnectAttempt = 0;
    _agentState = LiveKitAgentState.idle;
    _diagnostics.setMicTrackPhase(MediaTrackPhase.inactive);
    _diagnostics.setRemoteAudioPhase(MediaTrackPhase.inactive);
    _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.closed);
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _connectionEpoch++;
    _agentJoinTimeout?.cancel();
    _transcriptNotifyTimer?.cancel();
    _transcriptNotifyTimer = null;
    _stopStatsPolling();
    unawaited(_eventsSub?.cancel() ?? Future<void>.value());
    unawaited(_engine.dispose());
    super.dispose();
  }
}
