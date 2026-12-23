import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gemini_live/gemini_live.dart';

import '../models/transcript_entry.dart';
import 'bandwidth_meter.dart';
import 'live_audio_service.dart';
import 'live_connect_config.dart';
import 'reconnect_policy.dart';
import 'user_settings.dart';
import 'webrtc/gemini_backend_client.dart';
import 'webrtc/gemini_connection_state.dart';
import 'webrtc/gemini_diagnostics.dart';
import 'webrtc/gemini_webrtc_transport.dart';
import 'webrtc/local_gemini_backend.dart';
import 'webrtc/remote_gemini_backend.dart';

/// Owns the live session lifecycle: connection, mic streaming, playback,
/// barge-in, auto-reconnect, errors and cleanup.
///
/// Wraps the package's [GeminiLiveSessionController] (ChangeNotifier),
/// which manages connection state, transcripts (input AND output
/// transcriptions), barge-in detection, `GoAway` notices, and auto-reconnect
/// with session resumption. This manager wires the audio pipeline
/// ([LiveAudioService]), enforces single-session generation guards against
/// start/stop races, and maps package state onto the app's UI state machine.
class LiveSessionManager extends ChangeNotifier {
  LiveSessionManager({
    required UserSettings settings,
    required LiveAudioService audio,
    GeminiLiveReconnectPolicy? reconnectPolicy,
    GeminiBackendClient? backendClient,
    GeminiWebRTCTransport? webrtcTransport,
    GeminiDiagnostics? diagnostics,
  }) : settings_ = settings,
       audio_ = audio,
       _reconnectPolicy = reconnectPolicy ?? JitteredReconnectPolicy(),
       _diagnostics = diagnostics ?? GeminiDiagnostics(),
       _lastSystemInstruction = settings.systemInstruction,
       _lastTransportMode = settings.transportMode {
    _backend = backendClient ?? _buildDefaultBackend(settings, _diagnostics);
    _ownsBackend = backendClient == null;
    _webrtc =
        webrtcTransport ??
        GeminiWebRTCTransport(
          backend: _backend,
          diagnostics: _diagnostics,
          reconnectPolicy: _reconnectPolicy is JitteredReconnectPolicy
              ? _reconnectPolicy
              : JitteredReconnectPolicy(),
          onFatalError: _onWebRtcFatalError,
        );
    _ownsWebRtc = webrtcTransport == null;
    _diagnostics.setTransportMode(settings.transportMode);
    _diagnostics.setBackendKind(_backend.backendKindLabel);
    _webrtc.addListener(_onWebRtcChanged);
    settings_.addListener(_onSettingsChanged);
    final initialKey = _normalizedKey(settings_.apiKey);
    if (initialKey != null &&
        settings_.transportMode == LiveTransportMode.websocket) {
      _rebuildClient(initialKey);
    }
  }

  static GeminiBackendClient _buildDefaultBackend(
    UserSettings settings,
    GeminiDiagnostics diagnostics,
  ) {
    final remote = UserSettings.remoteBackendUrlFromEnvironment.trim();
    if (remote.isNotEmpty) {
      return RemoteGeminiBackend(
        baseUri: Uri.parse(remote),
        diagnostics: diagnostics,
      );
    }
    return LocalGeminiBackend(
      apiKeyProvider: () => settings.effectiveApiKey,
      diagnostics: diagnostics,
    );
  }

  /// Default voice chat model, per Google's Live API documentation. The
  /// effective model of a session is [model], driven by user settings.
  static const defaultModel = geminiLiveModel;

  /// Human-readable WebSocket transport identifier (kept for compatibility).
  static const transportLabel = 'WebSocket · BidiGenerateContent';

  /// Human-readable label matching the currently selected transport mode.
  String get activeTransportLabel =>
      settings_.transportMode == LiveTransportMode.webrtc
      ? 'WebRTC · Live Interactions (v1beta)'
      : transportLabel;

  final UserSettings settings_;
  final LiveAudioService audio_;
  final GeminiLiveReconnectPolicy _reconnectPolicy;
  final GeminiDiagnostics _diagnostics;
  late final GeminiBackendClient _backend;
  late final bool _ownsBackend;
  late final GeminiWebRTCTransport _webrtc;
  late final bool _ownsWebRtc;

  GoogleGenAI? _client;
  GeminiLiveSessionController? _controller;
  String? _clientApiKey;
  String _lastSystemInstruction;
  LiveTransportMode _lastTransportMode;
  int _keyGeneration = 0;
  int _sessionGeneration = 0;
  bool _isStarting = false;
  bool _isStopping = false;

  LiveSessionUiState _uiState = LiveSessionUiState.disconnected;
  String? _errorMessage;
  bool _wasInterrupted = false;
  bool _wasReconnecting = false;
  int? _lastSignature;

  StreamSubscription<Uint8List>? _incomingAudioSub;
  final BandwidthMeter _wsBandwidth = BandwidthMeter(isEstimated: true);
  Timer? _wsStatsTimer;
  final ValueNotifier<int> _interruptionPulse = ValueNotifier<int>(0);

  // ---------------------------------------------------------------------
  // Public state
  // ---------------------------------------------------------------------

  LiveSessionUiState get uiState => _uiState;
  String? get errorMessage => _errorMessage;
  bool get isConnected =>
      _uiState == LiveSessionUiState.listening ||
      _uiState == LiveSessionUiState.thinking ||
      _uiState == LiveSessionUiState.modelSpeaking ||
      _uiState == LiveSessionUiState.reconnecting;
  bool get isConnecting => _uiState == LiveSessionUiState.connecting;
  bool get isModelSpeaking => _controller?.isModelSpeaking ?? false;

  /// Incremented on every real barge-in interruption rising edge so the
  /// acoustic visualizer can render a fast, natural damped transition ripple.
  ValueListenable<int> get interruptionPulse => _interruptionPulse;

  /// Whether the controller or WebRTC transport is currently reconnecting.
  bool get isReconnecting => settings_.transportMode == LiveTransportMode.webrtc
      ? _webrtc.isReconnecting
      : (_controller?.isReconnecting ?? false);

  /// Current 1-based reconnect attempt while [isReconnecting] is true (0 idle).
  int get reconnectAttempt =>
      settings_.transportMode == LiveTransportMode.webrtc
      ? _webrtc.reconnectAttempt
      : (_controller?.reconnectAttempt ?? 0);

  /// Maximum automatic reconnect attempts before surfacing a terminal error.
  int get maxReconnectAttempts => _reconnectPolicy.maxAttempts;

  /// Whether the server has supplied a session resumption handle (WebSocket).
  bool get isSessionResumable =>
      settings_.transportMode == LiveTransportMode.websocket &&
      (_controller?.isSessionResumable ?? false);

  /// Whether a server `GoAway` notice was received for the active session.
  bool get hasGoAwayNotice =>
      settings_.transportMode == LiveTransportMode.websocket &&
      _controller?.lastGoAway != null;

  /// Quantitative non-sensitive connection/latency metrics (WebSocket).
  GeminiConnectionMetricsTracker? get connectionMetrics =>
      _controller?.connectionMetrics;

  /// Active transport mode (`webrtc` or `websocket`).
  LiveTransportMode get transportMode => settings_.transportMode;

  /// Observable non-sensitive diagnostics for backend + WebRTC + audio.
  GeminiDiagnostics get diagnostics => _diagnostics;

  /// Immutable snapshot of current non-sensitive diagnostics.
  GeminiDiagnosticsSnapshot get diagnosticsSnapshot => _diagnostics.snapshot;

  /// Speakerphone state for WebRTC sessions.
  bool get speakerphoneOn => _webrtc.speakerphoneOn;

  /// Live model used by the next connection (user-selectable).
  String get model => settings_.model;

  /// The API key the current client/controller were built with (in-memory
  /// only, never logged). `null` when no client exists. Exposed so tests
  /// can prove a key change rebuilds the client instead of silently
  /// reusing the stale one.
  String? get clientApiKey => _clientApiKey;

  /// Test seam: the package controller created for the current key.
  @visibleForTesting
  GeminiLiveSessionController? get controllerForTest => _controller;

  /// Chronological transcript from the active transport.
  List<LiveTranscriptItem> get transcripts =>
      settings_.transportMode == LiveTransportMode.webrtc
      ? _webrtc.transcripts
      : (_controller?.transcripts ?? const []);

  LiveAudioService get audio => audio_;

  // ---------------------------------------------------------------------
  // Session lifecycle
  // ---------------------------------------------------------------------

  /// Opens a live session. Returns a user-facing error message, or null
  /// on success. Mic permission is requested BEFORE the WebSocket
  /// handshake so the permission dialog is not racing the connection.
  Future<String?> start() async {
    if (isConnected || isConnecting || _isStarting) return null;
    if (settings_.transportMode == LiveTransportMode.webrtc) {
      return _startWebRtc();
    }
    final apiKey = _normalizedKey(settings_.apiKey);
    if (apiKey == null) {
      const msg = 'Aucune clé API configurée. Ouvrez les paramètres.';
      _setError(msg);
      _setUiState(LiveSessionUiState.error);
      return msg;
    }

    final generation = ++_sessionGeneration;
    _isStarting = true;
    _isStopping = false;
    _wasReconnecting = false;
    _wsBandwidth.reset();
    _diagnostics.resetSessionMetrics();
    _diagnostics.setTransportMode(LiveTransportMode.websocket);

    try {
      if (_clientApiKey != apiKey || _controller == null) {
        _rebuildClient(apiKey);
      }
      final controller = _controller!;

      _setError(null);
      _setUiState(LiveSessionUiState.connecting);

      final micGranted = await audio_.ensureMicPermission();
      if (generation != _sessionGeneration || _isStopping) return null;
      if (!micGranted) {
        const msg = 'Permission micro refusée. Activez-la dans les réglages.';
        _setError(msg);
        _setUiState(LiveSessionUiState.error);
        return msg;
      }

      // Each manual start is a fresh conversation; the controller's own
      // auto-reconnect (same controller) keeps its history untouched.
      controller.clearHistory();
      _lastSystemInstruction = settings_.systemInstruction;

      try {
        await controller.connect(
          buildLiveConnectParameters(
            settings: settings_,
            callbacks: LiveCallbacks(
              onOpen: () {
                if (generation != _sessionGeneration ||
                    _isStopping ||
                    !identical(_controller, controller)) {
                  return;
                }
                _wasReconnecting = false;
                _errorMessage = null;
                if (_uiState == LiveSessionUiState.connecting ||
                    _uiState == LiveSessionUiState.error) {
                  _setUiState(LiveSessionUiState.listening);
                } else {
                  notifyListeners();
                }
              },
              onError: (e, st) {
                if (generation != _sessionGeneration ||
                    _isStopping ||
                    !identical(_controller, controller)) {
                  return;
                }
                // Never interpolate raw errors: socket errors can embed
                // the request URL, which carries the API key.
                debugPrint('Live error (${e.runtimeType})');
                if (controller.isReconnecting) return;
                _setUiState(LiveSessionUiState.error);
                _setError(
                  'Erreur de session. Vérifiez la clé API et le réseau, '
                  'puis relancez la conversation.',
                );
              },
              onClose: (code, reason) {
                if (generation != _sessionGeneration ||
                    _isStopping ||
                    !identical(_controller, controller)) {
                  return;
                }
                debugPrint('Live closed: code=$code');
                // The controller runs _handleClose() before invoking onClose,
                // so isReconnecting is already true if a retry is scheduled.
                if (controller.isReconnecting) {
                  _wasReconnecting = true;
                  notifyListeners();
                  return;
                }
                if (controller.state == LiveSessionState.disconnected &&
                    !controller.isConnected) {
                  unawaited(_stopAudioQuietly());
                  _setError(
                    'La conversation s’est interrompue. Touchez le micro '
                    'pour reprendre.',
                  );
                  _setUiState(LiveSessionUiState.error);
                }
              },
            ),
          ),
        );
      } catch (e) {
        if (generation != _sessionGeneration || _isStopping) return null;
        debugPrint('Connect failed (${e.runtimeType})');
        const netMsg =
            'Connexion impossible. Vérifiez votre réseau et votre clé API.';
        _setError(netMsg);
        _setUiState(LiveSessionUiState.error);
        return netMsg;
      }

      if (generation != _sessionGeneration ||
          _isStopping ||
          !identical(_controller, controller)) {
        return null;
      }

      // Outgoing: mic PCM (16 kHz, mono) -> controller -> Gemini.
      final micError = await audio_.startMic((chunk) {
        if (generation != _sessionGeneration ||
            _isStopping ||
            !identical(_controller, controller)) {
          return;
        }
        _wsBandwidth.recordSent(
          BandwidthMeter.estimateWebSocketWireBytes(
            chunk.length,
            isOutgoing: true,
          ),
        );
        controller.sendRealtimeAudio(chunk);
      });

      if (generation != _sessionGeneration ||
          _isStopping ||
          !identical(_controller, controller)) {
        await audio_.stopMic();
        return null;
      }

      if (micError != null) {
        _setError(micError);
        _setUiState(LiveSessionUiState.error);
        await stop();
        return micError;
      }

      // Incoming: Gemini PCM (24 kHz mono) -> audio playback. Chunks that
      // arrive while an interruption is flagged belong to the cancelled
      // response and are dropped, never played.
      await _incomingAudioSub?.cancel();
      if (generation != _sessionGeneration ||
          _isStopping ||
          !identical(_controller, controller)) {
        await audio_.stopMic();
        return null;
      }
      _incomingAudioSub = controller.incomingAudioStream.listen(
        (pcm) {
          if (generation != _sessionGeneration ||
              _isStopping ||
              !identical(_controller, controller)) {
            return;
          }
          _wsBandwidth.recordReceived(
            BandwidthMeter.estimateWebSocketWireBytes(
              pcm.length,
              isOutgoing: false,
            ),
          );
          if (controller.isInterrupted) return;
          audio_.playPcmChunk(pcm);
        },
        onError: (Object e) =>
            debugPrint('Incoming audio error (${e.runtimeType})'),
        cancelOnError: false,
      );

      _startWsStatsPolling();
      _setUiState(LiveSessionUiState.listening);
      return null;
    } finally {
      if (generation == _sessionGeneration) {
        _isStarting = false;
      }
    }
  }

  Future<String?> _startWebRtc() async {
    if (!settings_.hasRemoteBackend &&
        _normalizedKey(settings_.effectiveApiKey) == null) {
      const msg = 'Aucune clé API configurée. Ouvrez les paramètres.';
      _setError(msg);
      _setUiState(LiveSessionUiState.error);
      return msg;
    }

    final generation = ++_sessionGeneration;
    _isStarting = true;
    _isStopping = false;
    _wasReconnecting = false;
    _diagnostics.setTransportMode(LiveTransportMode.webrtc);

    try {
      _setError(null);
      _setUiState(LiveSessionUiState.connecting);

      final micGranted = await audio_.ensureMicPermission();
      if (generation != _sessionGeneration || _isStopping) return null;
      if (!micGranted) {
        const msg = 'Permission micro refusée. Activez-la dans les réglages.';
        _diagnostics.setMicTrackPhase(MediaTrackPhase.error);
        _diagnostics.recordError('mic', msg);
        _setError(msg);
        _setUiState(LiveSessionUiState.error);
        return msg;
      }

      final request = GeminiSessionRequest(
        model: settings_.model,
        systemInstruction: settings_.systemInstruction,
        voice: settings_.voice,
        languageCode: settings_.language,
        store: false,
      );

      final error = await _webrtc.connect(request);
      if (generation != _sessionGeneration || _isStopping) {
        await _webrtc.disconnect();
        return null;
      }
      if (error != null) {
        _setError(error);
        _setUiState(LiveSessionUiState.error);
        return error;
      }
      _setUiState(LiveSessionUiState.listening);
      return null;
    } finally {
      if (generation == _sessionGeneration) {
        _isStarting = false;
      }
    }
  }

  Future<void> setSpeakerphoneOn(bool enabled) =>
      _webrtc.setSpeakerphoneOn(enabled);

  void _startWsStatsPolling() {
    _wsStatsTimer?.cancel();
    _wsBandwidth.sample();
    _wsStatsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isStopping ||
          settings_.transportMode != LiveTransportMode.websocket ||
          !isConnected) {
        return;
      }
      _diagnostics.setBandwidth(_wsBandwidth.sample());
    });
  }

  void _stopWsStatsPolling() {
    _wsStatsTimer?.cancel();
    _wsStatsTimer = null;
  }

  Future<void> _stopAudioQuietly() async {
    _stopWsStatsPolling();
    await _incomingAudioSub?.cancel();
    _incomingAudioSub = null;
    await audio_.stopMic();
    await audio_.stopPlayback();
  }

  /// Stops everything: invalidates in-flight starts, closes WebRTC (if open),
  /// stops mic and playback, then closes the WebSocket session.
  Future<void> stop() async {
    _sessionGeneration++;
    _isStarting = false;
    _isStopping = true;
    _wasReconnecting = false;
    _stopWsStatsPolling();
    await _incomingAudioSub?.cancel();
    _incomingAudioSub = null;
    await audio_.stopMic();
    await audio_.stopPlayback();
    try {
      await _webrtc.disconnect();
    } catch (_) {
      // WebRTC already closed.
    }
    try {
      _controller?.stopUserSpeaking();
      await _controller?.disconnect();
    } catch (_) {
      // Session already gone.
    } finally {
      _isStopping = false;
    }
    _wasInterrupted = false;
    _setUiState(LiveSessionUiState.disconnected);
  }

  /// Called when the app goes to background or detaches: Android suspends the
  /// microphone there, so the session is stopped cleanly instead of
  /// leaking a live mic/WebSocket. The user relaunches by tapping the
  /// mic button again.
  Future<void> suspendForBackground() => stop();

  /// Sends a written message. The controller logs the user turn in its
  /// transcript before transmitting it.
  bool sendText(String message) {
    final text = message.trim();
    if (text.isEmpty) return false;
    if (!isConnected) {
      _setError(
        'La session est coupée : lancez la conversation avant d’écrire.',
      );
      return false;
    }
    if (settings_.transportMode == LiveTransportMode.webrtc) {
      if (settings_.model == 'gemini-live-duplex-1') {
        _setError(
          'Le modèle gemini-live-duplex-1 ne prend pas en charge les '
          'messages texte en cours de session.',
        );
        return false;
      }
      unawaited(
        _webrtc
            .sendText(text)
            .then((ok) {
              if (!ok) {
                _setError(
                  'Impossible d’envoyer le message sur le DataChannel WebRTC.',
                );
              }
            })
            .catchError((Object e) {
              debugPrint('WebRTC sendText failed (${e.runtimeType})');
              _setError('Impossible d’envoyer le message.');
            }),
      );
      return true;
    }
    final controller = _controller;
    if (controller == null) {
      _setError(
        'La session est coupée : lancez la conversation avant d’écrire.',
      );
      return false;
    }
    try {
      controller.sendRealtimeText(text);
      return true;
    } catch (e) {
      debugPrint('WebSocket sendText failed (${e.runtimeType})');
      _setError('Impossible d’envoyer le message.');
      return false;
    }
  }

  // ---------------------------------------------------------------------
  // Controller -> UI state mapping
  // ---------------------------------------------------------------------

  void _onControllerChanged() {
    final controller = _controller;
    if (controller == null) return;

    // Barge-in: flush obsolete queued audio exactly once per
    // interruption (rising edge), not on every notification while the
    // flag stays set.
    final interruptedNow = controller.isInterrupted;
    if (interruptedNow && !_wasInterrupted) {
      audio_.flushPlayback();
      _interruptionPulse.value++;
    }
    _wasInterrupted = interruptedNow;

    // Detect exhausted automatic reconnection attempts so the UI never
    // silently stays disconnected after displaying a reconnect notice.
    final reconnectingNow = controller.isReconnecting;
    if (_wasReconnecting &&
        !reconnectingNow &&
        !controller.isConnected &&
        !_isStopping &&
        _uiState != LiveSessionUiState.disconnected &&
        _uiState != LiveSessionUiState.error) {
      _errorMessage =
          'La reconnexion a échoué après plusieurs tentatives. '
          'Relancez la conversation.';
      _uiState = LiveSessionUiState.error;
      unawaited(_stopAudioQuietly());
    }
    _wasReconnecting = reconnectingNow;

    // Map real controller signals (reconnecting -> speaking -> thinking -> listening)
    // onto the UI state machine. The signature guard below performs the single
    // notifyListeners() for this event.
    if (_uiState != LiveSessionUiState.disconnected &&
        _uiState != LiveSessionUiState.error) {
      if (reconnectingNow) {
        _uiState = LiveSessionUiState.reconnecting;
      } else if (controller.isModelSpeaking) {
        _uiState = LiveSessionUiState.modelSpeaking;
      } else if (controller.isThinking) {
        _uiState = LiveSessionUiState.thinking;
      } else if (controller.isConnected &&
          (_uiState == LiveSessionUiState.modelSpeaking ||
              _uiState == LiveSessionUiState.thinking ||
              _uiState == LiveSessionUiState.reconnecting)) {
        _uiState = LiveSessionUiState.listening;
      }
    }

    // The controller notifies on every mic chunk (~20-50/s). Only
    // propagate when something visible actually changed.
    final transcripts = controller.transcripts;
    final last = transcripts.isEmpty ? null : transcripts.last;
    final signature = Object.hash(
      _uiState,
      controller.isModelSpeaking,
      controller.isThinking,
      controller.isReconnecting,
      controller.reconnectAttempt,
      controller.isSessionResumable,
      controller.lastGoAway != null,
      transcripts.length,
      last?.role,
      last?.text,
    );
    if (signature != _lastSignature) {
      _lastSignature = signature;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------
  // Client / settings
  // ---------------------------------------------------------------------

  static String? _normalizedKey(String? key) {
    final trimmed = key?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  void _rebuildClient(String apiKey) {
    _teardownClient();
    _client = GoogleGenAI(apiKey: apiKey);
    _clientApiKey = apiKey;
    _controller = GeminiLiveSessionController(
      liveService: _client!.live,
      reconnectPolicy: _reconnectPolicy,
    );
    // Attached exactly once per controller instance (here, not in
    // start()) so stop/start cycles never stack duplicate listeners.
    _controller!.addListener(_onControllerChanged);
  }

  void _teardownClient() {
    final sub = _incomingAudioSub;
    _incomingAudioSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    _controller?.removeListener(_onControllerChanged);
    _controller?.dispose();
    _controller = null;
    _client?.close();
    _client = null;
    _clientApiKey = null;
    _wasInterrupted = false;
    _wasReconnecting = false;
    _lastSignature = null;
  }

  void _onWebRtcChanged() {
    if (settings_.transportMode != LiveTransportMode.webrtc || _isStopping) {
      return;
    }
    if (_webrtc.isReconnecting &&
        _uiState != LiveSessionUiState.disconnected &&
        _uiState != LiveSessionUiState.error) {
      _setUiState(LiveSessionUiState.reconnecting);
    } else if (_webrtc.isConnected &&
        (_uiState == LiveSessionUiState.connecting ||
            _uiState == LiveSessionUiState.reconnecting)) {
      _setUiState(LiveSessionUiState.listening);
    } else if (!_webrtc.isConnected &&
        !_webrtc.isReconnecting &&
        (_uiState == LiveSessionUiState.listening ||
            _uiState == LiveSessionUiState.thinking ||
            _uiState == LiveSessionUiState.modelSpeaking ||
            _uiState == LiveSessionUiState.reconnecting)) {
      _setUiState(LiveSessionUiState.disconnected);
    } else {
      notifyListeners();
    }
  }

  void _onWebRtcFatalError(String message) {
    if (_isStopping) return;
    _setError(message);
    _setUiState(LiveSessionUiState.error);
  }

  void _onSettingsChanged() {
    final nextTransport = settings_.transportMode;
    var transportChanged = false;
    if (nextTransport != _lastTransportMode) {
      _lastTransportMode = nextTransport;
      transportChanged = true;
      _diagnostics.setTransportMode(nextTransport);
      if (isConnected || isConnecting) {
        unawaited(stop());
      }
    }

    final key = _normalizedKey(settings_.apiKey);
    if (key == _clientApiKey) {
      final nextInstruction = settings_.systemInstruction;
      if (nextInstruction != _lastSystemInstruction) {
        _lastSystemInstruction = nextInstruction;
        final controller = _controller;
        if (settings_.transportMode == LiveTransportMode.websocket &&
            isConnected &&
            controller != null &&
            controller.isConnected) {
          try {
            controller.sendContextUpdate(systemInstruction: nextInstruction);
          } catch (e) {
            debugPrint('Context update failed (${e.runtimeType})');
          }
        }
      }
      if (!transportChanged || (!isConnected && !isConnecting)) {
        notifyListeners();
      }
      return;
    }
    final generation = ++_keyGeneration;
    _sessionGeneration++;
    unawaited(_handleApiKeyChange(key, generation));
  }

  Future<void> _handleApiKeyChange(String? key, int generation) async {
    try {
      await stop();
    } catch (_) {
      // Session already gone; teardown below is unconditional.
    }
    if (generation != _keyGeneration) return; // superseded by a newer key
    _teardownClient();
    if (key != null) _rebuildClient(key);
    notifyListeners();
  }

  void _setError(String? message) {
    _errorMessage = message;
    notifyListeners();
  }

  void _setUiState(LiveSessionUiState state) {
    if (_uiState == state) return;
    _uiState = state;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    if (_uiState == LiveSessionUiState.error) {
      _setUiState(LiveSessionUiState.disconnected);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Cleanup
  // ---------------------------------------------------------------------

  @override
  void dispose() {
    _sessionGeneration++;
    _isStarting = false;
    _isStopping = true;
    _stopWsStatsPolling();
    settings_.removeListener(_onSettingsChanged);
    _webrtc.removeListener(_onWebRtcChanged);
    if (_ownsWebRtc) {
      _webrtc.dispose();
    }
    if (_ownsBackend) {
      unawaited(_backend.dispose());
    }
    _teardownClient();
    _diagnostics.dispose();
    _interruptionPulse.dispose();
    super.dispose();
  }
}
