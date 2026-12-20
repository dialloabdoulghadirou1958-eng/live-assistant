import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gemini_live/gemini_live.dart';

import '../models/transcript_entry.dart';
import 'live_audio_service.dart';
import 'live_connect_config.dart';
import 'user_settings.dart';

/// Owns the live session lifecycle: connection, mic streaming, playback,
/// barge-in, errors and cleanup.
///
/// Wraps the package's [GeminiLiveSessionController] (ChangeNotifier),
/// which already manages connection state, transcripts (input AND output
/// transcriptions), barge-in detection and auto-reconnect with session
/// resumption. This manager adds the audio pipeline ([LiveAudioService])
/// the package deliberately leaves out, and maps package state onto the
/// app's UI state machine.
class LiveSessionManager extends ChangeNotifier {
  LiveSessionManager({
    required UserSettings settings,
    required LiveAudioService audio,
  }) : settings_ = settings,
       audio_ = audio {
    settings_.addListener(_onSettingsChanged);
  }

  /// Default voice chat model, per Google's Live API documentation. The
  /// effective model of a session is [model], driven by user settings.
  static const defaultModel = geminiLiveModel;

  final UserSettings settings_;
  final LiveAudioService audio_;

  GoogleGenAI? _client;
  GeminiLiveSessionController? _controller;
  String? _clientApiKey;
  int _keyGeneration = 0;

  LiveSessionUiState _uiState = LiveSessionUiState.disconnected;
  String? _errorMessage;
  bool _wasInterrupted = false;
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
    if (isConnected || isConnecting) return null;
    final apiKey = _normalizedKey(settings_.apiKey);
    if (apiKey == null) {
      const msg = 'Aucune clé API configurée. Ouvrez les paramètres.';
      _setError(msg);
      _setUiState(LiveSessionUiState.error);
      return msg;
    }

    if (_clientApiKey != apiKey || _controller == null) {
      _rebuildClient(apiKey);
    }
    final controller = _controller!;

    _setError(null);
    _setUiState(LiveSessionUiState.connecting);

    final micGranted = await audio_.ensureMicPermission();
    if (!micGranted) {
      const msg = 'Permission micro refusée. Activez-la dans les réglages.';
      _setError(msg);
      _setUiState(LiveSessionUiState.error);
      return msg;
    }

    // Each manual start is a fresh conversation; the controller's own
    // auto-reconnect (same controller) keeps its history untouched.
    controller.clearHistory();

    try {
      await controller.connect(
        buildLiveConnectParameters(
          settings: settings_,
          callbacks: LiveCallbacks(
            onOpen: () {
              if (_uiState == LiveSessionUiState.connecting) {
                _setUiState(LiveSessionUiState.listening);
              }
            },
            onError: (e, st) {
              // Never interpolate raw errors: socket errors can embed
              // the request URL, which carries the API key.
              debugPrint('Live error (${e.runtimeType})');
              _setUiState(LiveSessionUiState.error);
              _setError(
                'Erreur de session. Vérifiez la clé API et le réseau, '
                'puis relancez la conversation.',
              );
            },
            onClose: (code, reason) {
              debugPrint('Live closed: code=$code');
              // The controller auto-reconnects abnormal closes; only
              // surface an error when it reports itself disconnected.
              if (controller.state == LiveSessionState.disconnected &&
                  !controller.isConnected) {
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
      debugPrint('Connect failed (${e.runtimeType})');
      const netMsg = 'Connexion impossible. Vérifiez la clé API et le réseau.';
      _setError(netMsg);
      _setUiState(LiveSessionUiState.error);
      return netMsg;
    }

    // Outgoing: mic PCM (16 kHz, mono) -> controller -> Gemini.
    final micError = await audio_.startMic(controller.sendRealtimeAudio);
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
    _incomingAudioSub = controller.incomingAudioStream.listen(
      (pcm) {
        if (_controller?.isInterrupted ?? false) return;
        audio_.playPcmChunk(pcm);
      },
      onError: (Object e) =>
          debugPrint('Incoming audio error (${e.runtimeType})'),
      cancelOnError: false,
    );

    _setUiState(LiveSessionUiState.listening);
    return null;
  }

  /// Stops everything: mic, playback, then the WebSocket session.
  Future<void> stop() async {
    await _incomingAudioSub?.cancel();
    _incomingAudioSub = null;
    await audio_.stopMic();
    await audio_.stopPlayback();
    try {
      _controller?.stopUserSpeaking();
      await _controller?.disconnect();
    } catch (_) {
      // Session already gone.
    }
    _wasInterrupted = false;
    _setUiState(LiveSessionUiState.disconnected);
  }

  /// Called when the app goes to background: Android suspends the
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
    _controller = GeminiLiveSessionController(liveService: _client!.live);
    // Attached exactly once per controller instance (here, not in
    // start()) so stop/start cycles never stack duplicate listeners.
    _controller!.addListener(_onControllerChanged);
  }

  void _teardownClient() {
    _controller?.removeListener(_onControllerChanged);
    _controller?.dispose();
    _controller = null;
    _client?.close();
    _client = null;
    _clientApiKey = null;
    _wasInterrupted = false;
    _lastSignature = null;
  }

  void _onSettingsChanged() {
    final key = _normalizedKey(settings_.apiKey);
    if (key == _clientApiKey) {
      notifyListeners();
      return;
    }
    final generation = ++_keyGeneration;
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
    settings_.removeListener(_onSettingsChanged);
    _incomingAudioSub?.cancel();
    _incomingAudioSub = null;
    _teardownClient();
    super.dispose();
  }
}
