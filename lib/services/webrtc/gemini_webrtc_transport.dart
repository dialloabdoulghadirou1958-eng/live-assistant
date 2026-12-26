import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:gemini_live/gemini_live.dart' show LiveTranscriptItem;
import 'package:http/http.dart' as http;

import '../bandwidth_meter.dart';
import '../network_profile.dart';
import '../reconnect_policy.dart';
import 'flutter_webrtc_engine.dart';
import 'gemini_backend_client.dart';
import 'gemini_connection_state.dart';
import 'gemini_diagnostics.dart';
import 'gemini_interaction_service.dart';
import 'gemini_webrtc_engine.dart';

/// Real WebRTC transport for Gemini Live Interactions API (`v1beta`).
///
/// Protocol flow (per official Google documentation):
/// 1. Ask [GeminiBackendClient] to create an interaction (`store: false`) and
///    mint an interaction-scoped ephemeral token (`auth_tokens/...`).
/// 2. Initialize [GeminiWebRtcEngine] (`RTCPeerConnection`, microphone RTP
///    track with AEC/NS/AGC, ordered `"events"` DataChannel, SDP offer).
/// 3. Exchange SDP offer/answer with
///    `POST /v1beta/interactions/{id}:webrtc`
///    (`x-goog-api-key: <auth_token>`, `Content-Type: application/json`,
///    body `{ "offer_sdp": ... }`, response `{ "answer_sdp": ... }`).
/// 4. Stream native RTP audio bidirectionally and parse JSON events received
///    on the `"events"` DataChannel (transcripts, errors, completion,
///    reconnect notices).
/// 5. On teardown, close all WebRTC resources deterministically and perform
///    best-effort token revocation on the backend.
class GeminiWebRTCTransport extends ChangeNotifier {
  GeminiWebRTCTransport({
    required this._backend,
    required this._diagnostics,
    GeminiWebRtcEngine Function()? engineFactory,
    http.Client? httpClient,
    JitteredReconnectPolicy? reconnectPolicy,
    NetworkDataProfile dataProfile = NetworkDataProfile.balanced,
    this.sdpTimeout = const Duration(seconds: 20),
    this.connectionTimeout = const Duration(seconds: 20),
    this.iceGatheringTimeout = const Duration(seconds: 4),
    this.onFatalError,
  }) : _engineFactory = engineFactory ?? FlutterWebRtcEngine.new,
       _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _reconnectPolicy = reconnectPolicy ?? JitteredReconnectPolicy(),
       _dataProfile = dataProfile,
       _abr = AdaptiveBitrateController(profile: dataProfile);

  final GeminiBackendClient _backend;
  final GeminiDiagnostics _diagnostics;
  final GeminiWebRtcEngine Function() _engineFactory;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final JitteredReconnectPolicy _reconnectPolicy;
  final Duration sdpTimeout;
  final Duration connectionTimeout;
  final Duration iceGatheringTimeout;
  final void Function(String message)? onFatalError;

  GeminiWebRtcEngine? _engine;
  GeminiSessionBootstrap? _bootstrap;
  GeminiSessionRequest? _activeRequest;
  Completer<void>? _connectedCompleter;
  Timer? _reconnectTimer;
  Timer? _statsTimer;
  Timer? _transcriptNotifyTimer;
  Stopwatch? _connectClock;
  final BandwidthMeter _bandwidthMeter = BandwidthMeter(isEstimated: false);
  final AdaptiveBitrateController _abr;
  NetworkDataProfile _dataProfile;
  int? _lastAppliedBitrateBps;
  bool _statsInFlight = false;

  int _generation = 0;
  int _reconnectAttempt = 0;
  bool _isConnected = false;
  bool _isReconnecting = false;
  bool _isClosing = false;
  bool _disposed = false;
  bool _speakerphoneOn = true;

  final List<LiveTranscriptItem> _transcripts = [];
  final Map<String, _OpenTranscriptStream> _openTranscriptStreams = {};
  String _activeModelText = '';
  String _activeUserText = '';

  bool get isConnected => _isConnected;
  bool get isReconnecting => _isReconnecting;
  int get reconnectAttempt => _reconnectAttempt;
  int get maxReconnectAttempts => _reconnectPolicy.maxAttempts;
  bool get speakerphoneOn => _speakerphoneOn;
  NetworkDataProfile get dataProfile => _dataProfile;
  AdaptiveQualityTier get adaptiveTier => _abr.currentTier;
  List<LiveTranscriptItem> get transcripts => List.unmodifiable(_transcripts);
  GeminiSessionBootstrap? get bootstrap => _bootstrap;

  /// Updates the active network data efficiency profile. If a WebRTC call is
  /// currently open, updates the sender's `maxBitrate` ceiling immediately
  /// without renegotiating SDP.
  Future<void> setDataProfile(NetworkDataProfile profile) async {
    _dataProfile = profile;
    _abr.setProfile(profile);
    _diagnostics.setNetworkProfileLabel(profile.label);
    final engine = _engine;
    if (_isConnected && engine != null) {
      final targetBps = _abr.currentBitrateBps;
      if (targetBps != _lastAppliedBitrateBps) {
        final applied = await engine.setMaxAudioBitrate(targetBps);
        if (applied) {
          _lastAppliedBitrateBps = targetBps;
        }
      }
    }
  }

  /// Full WebRTC connection sequence. Returns `null` on success or a
  /// sanitized, user-facing error message.
  Future<String?> connect(GeminiSessionRequest request) async {
    if (_disposed) return 'Transport WebRTC déjà libéré.';
    await disconnect(revokeCurrentToken: false);

    final gen = ++_generation;
    _isClosing = false;
    _activeRequest = request;
    _reconnectAttempt = 0;
    _transcripts.clear();
    _openTranscriptStreams.clear();
    _activeModelText = '';
    _activeUserText = '';
    _bandwidthMeter.reset();
    _abr.reset();
    _lastAppliedBitrateBps = null;
    _diagnostics.resetSessionMetrics();
    _diagnostics.setNetworkProfileLabel(_dataProfile.label);
    _diagnostics.setTransportMode(LiveTransportMode.webrtc);

    return _openOnce(gen: gen, request: request, reuseBootstrap: false);
  }

  Future<String?> _openOnce({
    required int gen,
    required GeminiSessionRequest request,
    required bool reuseBootstrap,
  }) async {
    final connectSw = Stopwatch()..start();
    _connectClock = connectSw;

    try {
      // 1. Bootstrap interaction + ephemeral token through backend adapter.
      GeminiSessionBootstrap bootstrap;
      if (reuseBootstrap && _bootstrap != null) {
        final existing = _bootstrap!;
        if (existing.token.isExpiredAt(DateTime.now().toUtc())) {
          _diagnostics.setTokenStatus(TokenStatus.expired);
          final refreshed = await _backend.refreshToken(
            interactionId: existing.interaction.id,
            ttl: request.tokenTtl,
          );
          if (!_isCurrent(gen)) return null;
          bootstrap = GeminiSessionBootstrap(
            interaction: existing.interaction,
            token: refreshed,
            iceServers: existing.iceServers,
            webrtcBaseUrl: existing.webrtcBaseUrl,
          );
        } else {
          bootstrap = existing;
        }
      } else {
        bootstrap = await _backend.createSession(request);
        if (!_isCurrent(gen)) {
          await _backend.revokeToken(bootstrap.token);
          return null;
        }
      }
      _bootstrap = bootstrap;

      // 2. Initialize native WebRTC peer connection, mic track, DataChannel.
      final engine = _engineFactory();
      _engine = engine;
      final connectedCompleter = Completer<void>();
      _connectedCompleter = connectedCompleter;

      final callbacks = GeminiWebRtcEngineCallbacks(
        onConnectionPhase: (phase) => _handleConnectionPhase(gen, phase),
        onIcePhase: (phase) {
          if (!_isCurrent(gen)) return;
          _diagnostics.setIcePhase(phase);
          if (phase == IcePhase.connected || phase == IcePhase.completed) {
            if (!connectedCompleter.isCompleted) {
              connectedCompleter.complete();
            }
          }
        },
        onDataChannelPhase: (phase) {
          if (!_isCurrent(gen)) return;
          _diagnostics.setDataChannelPhase(phase);
        },
        onMicTrackPhase: (phase) {
          if (!_isCurrent(gen)) return;
          _diagnostics.setMicTrackPhase(phase);
        },
        onRemoteAudioPhase: (phase) {
          if (!_isCurrent(gen)) return;
          _diagnostics.setRemoteAudioPhase(phase);
        },
        onDataChannelMessage: (raw) => _handleDataChannelMessage(gen, raw),
        onFirstRemoteAudio: () {
          if (!_isCurrent(gen)) return;
          final elapsed = _connectClock?.elapsedMilliseconds;
          if (elapsed != null) {
            _diagnostics.recordTimeToFirstAudio(elapsed);
          }
          notifyListeners();
        },
      );

      final sdpOffer = await engine.prepareOffer(
        iceServers: bootstrap.iceServers,
        callbacks: callbacks,
        iceGatheringTimeout: iceGatheringTimeout,
        preferSpeaker: _speakerphoneOn,
        opusConfig: _dataProfile.opusConfig,
      );
      if (!_isCurrent(gen)) {
        await engine.close();
        return null;
      }

      // 3. Exchange SDP offer/answer with `/v1beta/interactions/{id}:webrtc`.
      _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.exchangingSdp);
      final sdpAnswer = await _exchangeSdpOffer(
        bootstrap: bootstrap,
        sdpOffer: sdpOffer,
      );
      if (!_isCurrent(gen)) {
        await engine.close();
        return null;
      }

      // 4. Apply remote SDP answer.
      _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.connecting);
      await engine.applyAnswer(sdpAnswer);
      if (!_isCurrent(gen)) {
        await engine.close();
        return null;
      }

      // 5. Wait for ICE / PeerConnection to genuinely establish.
      await connectedCompleter.future.timeout(connectionTimeout);
      if (!_isCurrent(gen)) {
        await engine.close();
        return null;
      }

      connectSw.stop();
      _isConnected = true;
      _isReconnecting = false;
      _reconnectAttempt = 0;
      _diagnostics.setWebRtcPhase(
        WebRtcConnectionPhase.connected,
        connectMs: connectSw.elapsedMilliseconds,
      );
      final initialBitrate = _abr.currentBitrateBps;
      if (await engine.setMaxAudioBitrate(initialBitrate)) {
        _lastAppliedBitrateBps = initialBitrate;
      }
      _startStatsPolling(gen);
      await engine.setSpeakerphoneOn(_speakerphoneOn);
      // Settle re-apply defeats late AudioSwitch / AVAudioSession overrides.
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 350), () async {
          if (_isCurrent(gen) && _isConnected && identical(_engine, engine)) {
            await engine.setSpeakerphoneOn(_speakerphoneOn);
          }
        }),
      );
      notifyListeners();
      return null;
    } on GeminiBackendException catch (e) {
      connectSw.stop();
      return _failConnection(gen, sanitizeSensitiveMessage(e.message));
    } on TimeoutException {
      connectSw.stop();
      return _failConnection(
        gen,
        'Délai dépassé lors de l’établissement de la connexion WebRTC.',
      );
    } on Object catch (e) {
      connectSw.stop();
      debugPrint('WebRTC connect failed (${e.runtimeType})');
      return _failConnection(
        gen,
        'Échec de connexion WebRTC (${e.runtimeType}). Vérifiez le réseau et '
        'la permission microphone.',
      );
    }
  }

  /// Calls `POST {webrtcBaseUrl}/{id}:webrtc` with `x-goog-api-key: {token}`
  /// and JSON body `{ "offer_sdp": sdpOffer }` (per official Live
  /// Interactions API / `googleapis/js-genai` contract).
  Future<String> _exchangeSdpOffer({
    required GeminiSessionBootstrap bootstrap,
    required String sdpOffer,
  }) async {
    final base = bootstrap.webrtcBaseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse(
      '$base/${Uri.encodeComponent(bootstrap.interaction.id)}:webrtc',
    );

    final http.Response response;
    try {
      response = await _httpClient
          .post(
            uri,
            headers: {
              'x-goog-api-key': bootstrap.token.value,
              'Content-Type': 'application/json',
              'Accept': 'application/json, application/sdp',
            },
            body: jsonEncode({'offer_sdp': sdpOffer}),
          )
          .timeout(sdpTimeout);
    } on Exception catch (e) {
      throw GeminiBackendException(
        'Échec de l’échange SDP (${e.runtimeType}).',
        code: 'SDP_NETWORK_ERROR',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GeminiBackendException(
        _extractSafeSdpError(
          response.body,
          fallback:
              'Signalisation WebRTC refusée (HTTP ${response.statusCode}).',
        ),
        statusCode: response.statusCode,
        code: 'SDP_HTTP_${response.statusCode}',
      );
    }

    final body = response.body.trim();
    if (body.isEmpty) {
      throw GeminiBackendException(
        'Réponse SDP vide reçue du serveur.',
        code: 'SDP_EMPTY',
      );
    }

    // Handle official JSON `{ "answer_sdp": ... }` (or `{ "sdp": ... }`)
    // and raw `application/sdp` fallbacks.
    if (body.startsWith('{')) {
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          final answerSdp = decoded['answer_sdp'] ?? decoded['sdp'];
          if (answerSdp is String && answerSdp.trim().isNotEmpty) {
            return answerSdp.trim();
          }
        }
      } on FormatException {
        // Fall through to validation error below.
      }
      throw GeminiBackendException(
        'Réponse SDP JSON invalide reçue du serveur.',
        code: 'SDP_INVALID_JSON',
      );
    }

    if (!body.contains('v=0')) {
      throw GeminiBackendException(
        'Contenu SDP inattendu reçu du serveur.',
        code: 'SDP_INVALID',
      );
    }
    return body;
  }

  String _extractSafeSdpError(String body, {required String fallback}) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          return sanitizeSensitiveMessage(err['message'] as String);
        }
        if (decoded['message'] is String) {
          return sanitizeSensitiveMessage(decoded['message'] as String);
        }
      }
    } catch (_) {
      // Ignore non-JSON error bodies.
    }
    return fallback;
  }

  void _handleConnectionPhase(int gen, WebRtcConnectionPhase phase) {
    if (!_isCurrent(gen) || _isClosing) return;
    _diagnostics.setWebRtcPhase(phase);

    if (phase == WebRtcConnectionPhase.connected) {
      _isConnected = true;
      _isReconnecting = false;
      final completer = _connectedCompleter;
      if (completer != null && !completer.isCompleted) {
        completer.complete();
      }
      _startStatsPolling(gen);
      notifyListeners();
      return;
    }

    if (phase == WebRtcConnectionPhase.reconnecting && _isConnected) {
      _scheduleReconnect(gen, forceNewInteraction: false);
      return;
    }

    if (phase == WebRtcConnectionPhase.failed) {
      final completer = _connectedCompleter;
      if (completer != null && !completer.isCompleted) {
        completer.completeError(StateError('WebRTC connection failed.'));
      } else if (_isConnected || _isReconnecting) {
        _scheduleReconnect(gen, forceNewInteraction: true);
      }
    }
  }

  void _handleDataChannelMessage(int gen, String raw) {
    if (!_isCurrent(gen)) return;
    _bandwidthMeter.recordControlReceived(utf8.encode(raw).length);
    Map<String, dynamic> event;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      event = decoded;
    } on FormatException {
      _diagnostics.recordError('datachannel', 'Message JSON invalide reçu.');
      return;
    }

    final type = (event['event_type'] ?? event['type'])?.toString() ?? '';
    switch (type) {
      case 'output.transcript.start':
        final streamId = event['transcript_id']?.toString() ?? '';
        final role = _normalizeRole(event['source']);
        if (streamId.isNotEmpty) {
          _openTranscriptStreams[streamId] = _OpenTranscriptStream(role: role);
        }
        break;
      case 'output.transcript':
      case 'output.transcript.delta':
        final streamId = event['transcript_id']?.toString() ?? '';
        final transcriptionType = event['transcription_type']?.toString() ?? '';
        final text = _extractTextField(event);
        if (text.isEmpty) break;
        if (streamId.isNotEmpty) {
          if (transcriptionType == 'interim') break;
          final stream = _openTranscriptStreams.putIfAbsent(
            streamId,
            () => _OpenTranscriptStream(role: _normalizeRole(event['source'])),
          );
          stream.buffer = type == 'output.transcript'
              ? text
              : '${stream.buffer}$text';
          _upsertTranscript(role: stream.role, text: stream.buffer);
        } else {
          final role = _normalizeRole(event['source']);
          if (role == 'user') {
            _activeUserText = type.endsWith('.delta')
                ? '$_activeUserText$text'
                : text;
            _upsertTranscript(role: 'user', text: _activeUserText);
          } else {
            _activeModelText = type.endsWith('.delta')
                ? '$_activeModelText$text'
                : text;
            _upsertTranscript(role: 'model', text: _activeModelText);
          }
        }
        break;
      case 'output.transcript.stop':
      case 'output.transcript.done':
        final streamId = event['transcript_id']?.toString() ?? '';
        final text = _extractTextField(event);
        if (streamId.isNotEmpty) {
          final stream = _openTranscriptStreams.remove(streamId);
          final role = stream?.role ?? _normalizeRole(event['source']);
          if (text.isNotEmpty) {
            _upsertTranscript(role: role, text: text);
          }
        } else {
          final role = _normalizeRole(event['source']);
          if (text.isNotEmpty) {
            _upsertTranscript(role: role, text: text);
          }
          if (role == 'user') {
            _activeUserText = '';
          } else {
            _activeModelText = '';
          }
        }
        break;
      case 'input.transcript':
      case 'input.transcript.delta':
        final text = _extractTextField(event);
        if (text.isNotEmpty) {
          _activeUserText = type.endsWith('.delta')
              ? '$_activeUserText$text'
              : text;
          _upsertTranscript(role: 'user', text: _activeUserText);
        }
        break;
      case 'input.transcript.stop':
      case 'input.transcript.done':
        final text = _extractTextField(event);
        if (text.isNotEmpty) {
          _upsertTranscript(role: 'user', text: text);
        }
        _activeUserText = '';
        break;
      case 'interaction.requires_reconnection':
        _scheduleReconnect(gen, forceNewInteraction: true);
        break;
      case 'interaction.completed':
        _diagnostics.setInteractionStatus(InteractionStatus.completed);
        unawaited(disconnect(revokeCurrentToken: false));
        break;
      case 'error':
      case 'session.error':
        final err = event['error'];
        final message = err is Map<String, dynamic>
            ? (err['message']?.toString() ?? 'Erreur de session WebRTC.')
            : (event['message']?.toString() ?? 'Erreur de session WebRTC.');
        final safe = sanitizeSensitiveMessage(message);
        _diagnostics.recordError('session', safe);
        onFatalError?.call(safe);
        break;
      default:
        break;
    }
  }

  String _normalizeRole(Object? source) {
    final value = source?.toString().trim().toLowerCase();
    if (value == 'user') return 'user';
    return 'model';
  }

  String _extractTextField(Map<String, dynamic> event) {
    final delta = event['delta'];
    if (delta is String) return delta;
    if (delta is Map<String, dynamic> && delta['text'] is String) {
      return delta['text'] as String;
    }
    final text = event['text'];
    if (text is String) return text;
    final transcript = event['transcript'];
    if (transcript is String) return transcript;
    return '';
  }

  void _upsertTranscript({required String role, required String text}) {
    if (_transcripts.isNotEmpty && _transcripts.last.role == role) {
      _transcripts[_transcripts.length - 1] = LiveTranscriptItem(
        role: role,
        text: text,
        timestamp: _transcripts.last.timestamp,
      );
    } else {
      _transcripts.add(
        LiveTranscriptItem(role: role, text: text, timestamp: DateTime.now()),
      );
    }
    _scheduleTranscriptNotify();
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

  void _scheduleReconnect(int gen, {required bool forceNewInteraction}) {
    final request = _activeRequest;
    if (_disposed || _isClosing || request == null || !_isCurrent(gen)) return;
    if (_reconnectTimer != null) return;

    if (_reconnectAttempt >= _reconnectPolicy.maxAttempts) {
      const msg =
          'La reconnexion WebRTC a échoué après plusieurs tentatives. '
          'Relancez la conversation.';
      _isReconnecting = false;
      _isConnected = false;
      _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.failed);
      _diagnostics.recordError('reconnect', msg);
      onFatalError?.call(msg);
      notifyListeners();
      return;
    }

    final attemptIndex = _reconnectAttempt++;
    final delay = _reconnectPolicy.delayForAttempt(attemptIndex);
    _isReconnecting = true;
    _diagnostics.incrementReconnects();
    _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.reconnecting);
    notifyListeners();

    _reconnectTimer = Timer(delay, () async {
      _reconnectTimer = null;
      if (!_isCurrent(gen) || _isClosing || _disposed) return;

      final oldEngine = _engine;
      _engine = null;
      await oldEngine?.close();

      // With store: false, forceNewInteraction creates a fresh interaction and
      // mints a new ephemeral token when the previous session is gone.
      final error = await _openOnce(
        gen: gen,
        request: request,
        reuseBootstrap: !forceNewInteraction,
      );
      if (error != null && _isCurrent(gen) && !_isClosing) {
        _scheduleReconnect(gen, forceNewInteraction: true);
      }
    });
  }

  void _startStatsPolling(int gen) {
    if (_statsTimer != null || _disposed || _isClosing || !_isCurrent(gen)) {
      return;
    }
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_pollMediaStats(gen));
    });
  }

  void _stopStatsPolling() {
    _statsTimer?.cancel();
    _statsTimer = null;
    _statsInFlight = false;
  }

  Future<void> _pollMediaStats(int gen) async {
    if (_statsInFlight || !_isCurrent(gen) || _isClosing || !_isConnected) {
      return;
    }
    final engine = _engine;
    if (engine == null) return;
    _statsInFlight = true;
    try {
      final stats = await engine.getMediaStats();
      if (stats == null || !_isCurrent(gen) || _isClosing || !_isConnected) {
        return;
      }
      final decision = _abr.evaluate(
        packetsLost: stats.packetsLost,
        packetsReceived: stats.packetsReceived,
        jitterMs: stats.jitterMs,
        roundTripTimeMs: stats.roundTripTimeMs,
      );
      if (decision.changed ||
          _lastAppliedBitrateBps != decision.targetBitrateBps) {
        final applied = await engine.setMaxAudioBitrate(
          decision.targetBitrateBps,
        );
        if (applied) {
          _lastAppliedBitrateBps = decision.targetBitrateBps;
        }
      }
      final bw = _bandwidthMeter.updateFromCumulative(
        bytesSent: stats.bytesSent,
        bytesReceived: stats.bytesReceived,
      );
      _diagnostics.setBandwidth(
        bw,
        audioJitterMs: stats.jitterMs?.round(),
        packetsLost: stats.packetsLost,
        packetsSent: stats.packetsSent,
        packetsReceived: stats.packetsReceived,
        retransmittedPacketsSent: stats.retransmittedPacketsSent,
        roundTripTimeMs: stats.roundTripTimeMs?.round(),
        negotiatedCodec: stats.formattedCodec,
        adaptiveTierLabel: decision.tier.label,
        appliedAudioBitrateBps:
            _lastAppliedBitrateBps ?? stats.targetBitrateBps,
      );
    } finally {
      _statsInFlight = false;
    }
  }

  Future<String> _failConnection(int gen, String message) async {
    final safe = sanitizeSensitiveMessage(message);
    if (_isCurrent(gen)) {
      _stopStatsPolling();
      _isConnected = false;
      _isReconnecting = false;
      _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.failed);
      _diagnostics.recordError('webrtc', safe);
      final engine = _engine;
      _engine = null;
      await engine?.close();
      notifyListeners();
    }
    return safe;
  }

  /// Sends a text turn over the `"events"` DataChannel.
  ///
  /// Note: `gemini-live-duplex-1` does not support discrete mid-session text
  /// turns; callers receive `false` and an explicit error when unsupported.
  Future<bool> sendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    final engine = _engine;
    if (!_isConnected || engine == null) return false;
    if (_activeRequest?.model == 'gemini-live-duplex-1') {
      _diagnostics.recordError(
        'text',
        'gemini-live-duplex-1 ne prend pas en charge les messages texte en cours de session.',
      );
      return false;
    }
    final payload = jsonEncode({'event_type': 'input.text', 'text': trimmed});
    _bandwidthMeter.recordControlSent(utf8.encode(payload).length);
    await engine.sendEvent(payload);
    _upsertTranscript(role: 'user', text: trimmed);
    return true;
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    final engine = _engine;
    if (engine == null) return;
    await engine.setMicrophoneEnabled(enabled);
    _diagnostics.setMicTrackPhase(
      enabled ? MediaTrackPhase.active : MediaTrackPhase.muted,
    );
    notifyListeners();
  }

  Future<void> setSpeakerphoneOn(bool enabled) async {
    _speakerphoneOn = enabled;
    await _engine?.setSpeakerphoneOn(enabled);
    notifyListeners();
  }

  /// Clears in-memory transcripts and active streaming buffers for a new chat.
  void clearTranscripts() {
    if (_transcripts.isEmpty &&
        _openTranscriptStreams.isEmpty &&
        _activeModelText.isEmpty &&
        _activeUserText.isEmpty) {
      return;
    }
    _transcripts.clear();
    _openTranscriptStreams.clear();
    _activeModelText = '';
    _activeUserText = '';
    _flushTranscriptNotify();
  }

  /// Closes the peer connection, tracks, DataChannel, and optionally revokes
  /// the ephemeral token via the backend adapter.
  Future<void> disconnect({bool revokeCurrentToken = true}) async {
    _generation++;
    _isClosing = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _transcriptNotifyTimer?.cancel();
    _transcriptNotifyTimer = null;
    _stopStatsPolling();
    _isConnected = false;
    _isReconnecting = false;

    final completer = _connectedCompleter;
    _connectedCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }

    _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.closing);

    final engine = _engine;
    _engine = null;
    if (engine != null) {
      await engine.close();
    }

    final bootstrap = _bootstrap;
    _bootstrap = null;
    if (revokeCurrentToken && bootstrap != null) {
      unawaited(_backend.revokeToken(bootstrap.token));
    }

    _diagnostics.setMicTrackPhase(MediaTrackPhase.inactive);
    _diagnostics.setRemoteAudioPhase(MediaTrackPhase.inactive);
    _diagnostics.setDataChannelPhase(DataChannelPhase.closed);
    _diagnostics.setWebRtcPhase(WebRtcConnectionPhase.closed);
    _isClosing = false;
    notifyListeners();
  }

  bool _isCurrent(int gen) => !_disposed && gen == _generation;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _transcriptNotifyTimer?.cancel();
    _transcriptNotifyTimer = null;
    _stopStatsPolling();
    _openTranscriptStreams.clear();
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      unawaited(engine.close());
    }
    if (_ownsHttpClient) {
      _httpClient.close();
    }
    super.dispose();
  }
}

class _OpenTranscriptStream {
  _OpenTranscriptStream({required this.role});

  final String role;
  String buffer = '';
}
