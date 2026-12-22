import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gemini_live/gemini_live.dart';

import '../models/transcript_entry.dart';
import 'live_audio_service.dart';
import 'live_connect_config.dart';
import 'reconnect_policy.dart';
import 'user_settings.dart';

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
  }) : settings_ = settings,
       audio_ = audio,
       _reconnectPolicy = reconnectPolicy ?? JitteredReconnectPolicy(),
       _lastSystemInstruction = settings.systemInstruction {
    settings_.addListener(_onSettingsChanged);
  }

  /// Default voice chat model, per Google's Live API documentation. The
  /// effective model of a session is [model], driven by user settings.
  static const defaultModel = geminiLiveModel;

  /// Human-readable transport identifier (for diagnostics UI only).
  static const transportLabel = 'WebSocket · BidiGenerateContent';

  final UserSettings settings_;
  final LiveAudioService audio_;
  final GeminiLiveReconnectPolicy _reconnectPolicy;

  GoogleGenAI? _client;
  GeminiLiveSessionController? _controller;
  String? _clientApiKey;
  String _lastSystemInstruction;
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

  // ---------------------------------------------------------------------
  // Public state
  // ---------------------------------------------------------------------

  LiveSessionUiState get uiState => _uiState;
  String? get errorMessage => _errorMessage;
  bool get isConnected =>
      _uiState == LiveSessionUiState.listening ||
      _uiState == LiveSessionUiState.modelSpeaking;
  bool get isConnecting => _uiState == LiveSessionUiState.connecting;
  bool get isModelSpeaking => _controller?.isModelSpeaking ?? false;

  /// Whether the controller is currently running an automatic reconnect cycle.
  bool get isReconnecting => _controller?.isReconnecting ?? false;

  /// Current 1-based reconnect attempt while [isReconnecting] is true (0 idle).
  int get reconnectAttempt => _controller?.reconnectAttempt ?? 0;

  /// Maximum automatic reconnect attempts before surfacing a terminal error.
  int get maxReconnectAttempts => _reconnectPolicy.maxAttempts;

  /// Whether the server has supplied a session resumption handle.
  bool get isSessionResumable => _controller?.isSessionResumable ?? false;

  /// Whether a server `GoAway` notice was received for the active session.
  bool get hasGoAwayNotice => _controller?.lastGoAway != null;

  /// Quantitative non-sensitive connection/latency metrics (no keys, no text).
  GeminiConnectionMetricsTracker? get connectionMetrics =>
      _controller?.connectionMetrics;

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

  /// Chronological transcript straight from the package controller
  /// (user audio turns, user text turns, model output transcription).
  List<LiveTranscriptItem> get transcripts =>
      _controller?.transcripts ?? const [];

  LiveAudioService get audio => audio_;

  // ---------------------------------------------------------------------
  // Session lifecycle
  // ---------------------------------------------------------------------

  /// Opens a live session. Returns a user-facing error message, or null
  /// on success. Mic permission is requested BEFORE the WebSocket
  /// handshake so the permission dialog is not racing the connection.
  Future<String?> start() async {
    if (isConnected || isConnecting || _isStarting) return null;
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
                    'Session fermée (code $code). '
                    'Relancez la conversation.',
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
        const netMsg = 'Connexion impossible. Vérifiez la clé API et le réseau.';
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
          if (controller.isInterrupted) return;
          audio_.playPcmChunk(pcm);
        },
        onError: (Object e) =>
            debugPrint('Incoming audio error (${e.runtimeType})'),
        cancelOnError: false,
      );

      _setUiState(LiveSessionUiState.listening);
      return null;
    } finally {
      if (generation == _sessionGeneration) {
        _isStarting = false;
      }
    }
  }

  Future<void> _stopAudioQuietly() async {
    await _incomingAudioSub?.cancel();
    _incomingAudioSub = null;
    await audio_.stopMic();
    await audio_.stopPlayback();
  }

  /// Stops everything: invalidates in-flight starts, stops mic and playback,
  /// then closes the WebSocket session.
  Future<void> stop() async {
    _sessionGeneration++;
    _isStarting = false;
    _isStopping = true;
    _wasReconnecting = false;
    await _incomingAudioSub?.cancel();
    _incomingAudioSub = null;
    await audio_.stopMic();
    await audio_.stopPlayback();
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
    final controller = _controller;
    if (!isConnected || controller == null) {
      _setError(
        'La session est coupée : lancez la conversation avant d’écrire.',
      );
      return false;
    }
    try {
      controller.sendRealtimeText(text);
      return true;
    } catch (e) {
      _setError("Échec de l'envoi (${e.runtimeType}).");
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

    // Model speaking drives the UI state while connected. Assign the
    // field directly here: the signature guard below performs the
    // single notifyListeners() for this event.
    if (controller.isModelSpeaking &&
        _uiState == LiveSessionUiState.listening) {
      _uiState = LiveSessionUiState.modelSpeaking;
    } else if (!controller.isModelSpeaking &&
        _uiState == LiveSessionUiState.modelSpeaking) {
      _uiState = LiveSessionUiState.listening;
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

  void _onSettingsChanged() {
    final key = _normalizedKey(settings_.apiKey);
    if (key == _clientApiKey) {
      final nextInstruction = settings_.systemInstruction;
      if (nextInstruction != _lastSystemInstruction) {
        _lastSystemInstruction = nextInstruction;
        final controller = _controller;
        if (isConnected && controller != null && controller.isConnected) {
          try {
            controller.sendContextUpdate(systemInstruction: nextInstruction);
          } catch (e) {
            debugPrint('Context update failed (${e.runtimeType})');
          }
        }
      }
      notifyListeners();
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
    settings_.removeListener(_onSettingsChanged);
    _teardownClient();
    super.dispose();
  }
}
