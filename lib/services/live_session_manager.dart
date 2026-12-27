import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:gemini_live/gemini_live.dart';

import '../models/conversation_record.dart';
import '../models/transcript_entry.dart';
import 'audio_echo_guard.dart';
import 'bandwidth_meter.dart';
import 'conversation_history_store.dart';
import 'live_audio_service.dart';
import 'live_connect_config.dart';
import 'livekit/flutter_livekit_room_engine.dart';
import 'livekit/livekit_model_catalog.dart';
import 'livekit/livekit_room_engine.dart';
import 'livekit/livekit_transport.dart';
import 'network_profile.dart';
import 'reconnect_policy.dart';
import 'user_settings.dart';
import 'ws_audio_optimizer.dart';
import 'ws_protocol_sanitizer.dart';
import 'ws_transport_connector.dart';
import 'webrtc/gemini_backend_client.dart';
import 'webrtc/gemini_connection_state.dart';
import 'webrtc/gemini_diagnostics.dart';
import 'webrtc/gemini_interaction_service.dart';
import 'webrtc/gemini_webrtc_transport.dart';
import 'webrtc/local_gemini_backend.dart';
import 'webrtc/remote_gemini_backend.dart';

/// Returns true when a WebSocket close frame represents a permanent/config
/// error that automatic reconnection cannot resolve (e.g. invalid setup
/// argument `1007`, rejected key/model/policy `1008`, protocol errors,
/// application `4xxx` codes, or server `1011` carrying a config/auth error).
///
/// Transient drops (`1001` GoAway, `1006` network blip, `1012`/`1013`/`1014`,
/// generic `1011`) stay retryable so mobile Wi-Fi/4G handoffs keep recovering.
@visibleForTesting
bool isNonRetryableWsClose(int? code, String? reason) {
  if (code == null || code == 1000) return false;
  if (code == 1002 ||
      code == 1003 ||
      code == 1007 ||
      code == 1008 ||
      code == 1009 ||
      code == 1010 ||
      (code >= 4000 && code <= 4999)) {
    return true;
  }
  final lower = (reason ?? '').toLowerCase();
  if (lower.isEmpty) return false;
  const permanentMarkers = <String>[
    'not configured',
    'api key',
    'api_key',
    'unauthorized',
    'forbidden',
    'permission',
    'not found',
    'unsupported',
    'invalid argument',
    'invalid model',
    'quota',
    'billing',
    'http 401',
    'http 403',
    'http 404',
  ];
  return permanentMarkers.any(lower.contains);
}

/// Formats a user-facing French diagnostic message for a WebSocket close event
/// while strictly redacting any key/token/header material.
@visibleForTesting
String formatWsCloseMessage(int? code, String? reason) {
  final safeReason = sanitizeSensitiveMessage(reason ?? '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final shortReason = safeReason.length > 140
      ? '${safeReason.substring(0, 140)}…'
      : safeReason;
  final suffix = shortReason.isEmpty ? '' : ' : $shortReason';
  if (code == 1007) {
    return 'Paramètre de session refusé par Gemini (code 1007)$suffix';
  }
  if (code == 1008) {
    return 'Accès refusé par Gemini (code 1008 — clé, modèle ou quota)$suffix';
  }
  if (code == 1011 && shortReason.toLowerCase().contains('not configured')) {
    return 'Clé GEMINI_API_KEY absente sur le serveur (code 1011). '
        'Ajoutez-la dans les paramètres du projet.';
  }
  if (code != null) {
    return 'La conversation s’est interrompue (code $code)$suffix';
  }
  return 'La conversation s’est interrompue. Touchez le micro pour reprendre.';
}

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
    LiveKitRoomEngine? livekitEngine,
    LiveKitTransport? livekitTransport,
    GeminiDiagnostics? diagnostics,
    ConversationHistoryStore? historyStore,
    @visibleForTesting this.isWebOverride,
    @visibleForTesting this.platformOverride,
    @visibleForTesting DateTime Function()? clock,
  }) : settings_ = settings,
       audio_ = audio,
       _reconnectPolicy = reconnectPolicy ?? JitteredReconnectPolicy(),
       _diagnostics = diagnostics ?? GeminiDiagnostics(),
       _ownsDiagnostics = diagnostics == null,
       _history = historyStore ?? ConversationHistoryStore(),
       _ownsHistory = historyStore == null,
       _echoGuard = AudioEchoGuard(clock: clock),
       _vadGate = LocalVadSilenceGate(
         profile: settings.dataProfile.webSocketConfig,
         clock: clock,
       ),
       _coalescer = PcmChunkCoalescer(
         coalesceFrames: settings.dataProfile.webSocketConfig.coalesceFrames,
       ),
       _lastSystemInstruction = settings.systemInstruction,
       _lastModel = settings.model,
       _lastLivekitModel = settings.livekitModel,
       _lastLivekitConfigKey = _livekitConfigSignature(settings),
       _lastTransportMode = settings.transportMode,
       _lastSpeakerphoneOn = settings.speakerphoneEnabled,
       _lastWebBrowserSpeakerFix = settings.webBrowserSpeakerFix,
       _lastDataProfile = settings.dataProfile {
    _backend = backendClient ?? _buildDefaultBackend(settings, _diagnostics);
    _ownsBackend = backendClient == null;
    _webrtc =
        webrtcTransport ??
        GeminiWebRTCTransport(
          backend: _backend,
          diagnostics: _diagnostics,
          dataProfile: settings.dataProfile,
          reconnectPolicy: _reconnectPolicy is JitteredReconnectPolicy
              ? _reconnectPolicy
              : JitteredReconnectPolicy(),
          onFatalError: _onWebRtcFatalError,
        );
    _ownsWebRtc = webrtcTransport == null;
    _livekit =
        livekitTransport ??
        LiveKitTransport(
          engine: livekitEngine ?? FlutterLiveKitRoomEngine(),
          diagnostics: _diagnostics,
          onFatalError: _onLiveKitFatalError,
          onInterruption: _onLiveKitInterruption,
          clock: clock,
        );
    _ownsLiveKit = livekitTransport == null;
    _diagnostics.setTransportMode(settings.transportMode);
    _diagnostics.setNetworkProfileLabel(settings.dataProfile.label);
    _diagnostics.setWsCompressionStatus(
      policyLabel: settings.dataProfile.webSocketConfig.compressionPolicy.label,
    );
    _diagnostics.setBackendKind(_backend.backendKindLabel);
    unawaited(audio_.setSpeakerphoneOn(settings.speakerphoneEnabled));
    unawaited(_webrtc.setSpeakerphoneOn(settings.speakerphoneEnabled));
    unawaited(_webrtc.setDataProfile(settings.dataProfile));
    unawaited(_livekit.setDataProfile(settings.dataProfile));
    _webrtc.addListener(_onWebRtcChanged);
    _livekit.addListener(_onLiveKitChanged);
    settings_.addListener(_onSettingsChanged);
    final initialKey = _effectiveClientKey();
    if (initialKey != null &&
        settings_.transportMode == LiveTransportMode.websocket) {
      _rebuildClient(initialKey);
    }
  }

  static const _serverProxyClientSentinel = '__server_proxy__';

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
    final serverBase = settings.serverBackendBaseUri;
    if (serverBase != null) {
      return RemoteGeminiBackend(
        baseUri: serverBase,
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
  String get activeTransportLabel => switch (settings_.transportMode) {
    LiveTransportMode.livekit => 'LiveKit Cloud · Gemini Live',
    LiveTransportMode.webrtc => 'WebRTC · Live Interactions (v1beta)',
    LiveTransportMode.websocket => transportLabel,
  };

  final UserSettings settings_;
  final LiveAudioService audio_;
  final GeminiLiveReconnectPolicy _reconnectPolicy;
  final GeminiDiagnostics _diagnostics;
  final bool _ownsDiagnostics;
  final ConversationHistoryStore _history;
  final bool _ownsHistory;
  late final GeminiBackendClient _backend;
  late final bool _ownsBackend;
  late final GeminiWebRTCTransport _webrtc;
  late final bool _ownsWebRtc;
  late final LiveKitTransport _livekit;
  late final bool _ownsLiveKit;
  @visibleForTesting
  final bool? isWebOverride;
  @visibleForTesting
  final TargetPlatform? platformOverride;
  final AudioEchoGuard _echoGuard;
  final LocalVadSilenceGate _vadGate;
  final PcmChunkCoalescer _coalescer;

  GeminiLiveSessionController? _controller;
  String? _clientApiKey;
  String _lastSystemInstruction;
  String _lastModel;
  String _lastLivekitModel;
  String _lastLivekitConfigKey;
  LiveTransportMode _lastTransportMode;
  bool _lastSpeakerphoneOn;
  bool _lastWebBrowserSpeakerFix;
  NetworkDataProfile _lastDataProfile;

  static String _livekitConfigSignature(UserSettings s) =>
      '${LiveKitTokenSourceMode.developmentServer.name}|'
      '${s.effectiveLivekitDevTokenServerId}|${s.livekitAgentName}';
  bool _activeMicVoiceProcessing = true;
  int _keyGeneration = 0;
  int _sessionGeneration = 0;
  bool _isStarting = false;
  bool _isStopping = false;
  bool _disposed = false;

  LiveSessionUiState _uiState = LiveSessionUiState.disconnected;
  String? _errorMessage;
  bool _wasInterrupted = false;
  bool _wasReconnecting = false;
  bool _needsFreshController = false;
  int? _lastCloseCode;
  String? _lastCloseReason;
  String? _lastCloseErrorMessage;
  int? _lastSignature;
  int? _lastLivekitSignature;
  int? _lastWebRtcSignature;

  String? _activeConversationId;
  DateTime? _activeConversationCreatedAt;
  Timer? _historySyncTimer;
  Timer? _historyFlushTimer;
  int _conversationCounter = 0;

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
  bool get isModelSpeaking => switch (settings_.transportMode) {
    LiveTransportMode.livekit => _livekit.isModelSpeaking,
    LiveTransportMode.webrtc => false,
    LiveTransportMode.websocket => _controller?.isModelSpeaking ?? false,
  };

  /// Current LiveKit Cloud agent state (`idle`, `initializing`, `listening`,
  /// `thinking`, or `speaking`).
  LiveKitAgentState get livekitAgentState => _livekit.agentState;

  /// Incremented on every real barge-in interruption rising edge so the
  /// acoustic visualizer can render a fast, natural damped transition ripple.
  ValueListenable<int> get interruptionPulse => _interruptionPulse;

  /// Whether the controller, WebRTC, or LiveKit transport is currently reconnecting.
  bool get isReconnecting => switch (settings_.transportMode) {
    LiveTransportMode.livekit => _livekit.isReconnecting,
    LiveTransportMode.webrtc => _webrtc.isReconnecting,
    LiveTransportMode.websocket => _controller?.isReconnecting ?? false,
  };

  /// Current 1-based reconnect attempt while [isReconnecting] is true (0 idle).
  int get reconnectAttempt => switch (settings_.transportMode) {
    LiveTransportMode.livekit => _livekit.reconnectAttempt,
    LiveTransportMode.webrtc => _webrtc.reconnectAttempt,
    LiveTransportMode.websocket => _controller?.reconnectAttempt ?? 0,
  };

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

  /// Active transport mode (`livekit`, `webrtc`, or `websocket`).
  LiveTransportMode get transportMode => settings_.transportMode;

  /// Observable non-sensitive diagnostics for backend + WebRTC + audio.
  GeminiDiagnostics get diagnostics => _diagnostics;

  /// Immutable snapshot of current non-sensitive diagnostics.
  GeminiDiagnosticsSnapshot get diagnosticsSnapshot => _diagnostics.snapshot;

  /// Preferred hands-free loudspeaker state synced across WS and WebRTC.
  bool get speakerphoneOn => settings_.speakerphoneEnabled;

  /// Whether Android Chrome media-mode speaker routing is active (disables
  /// Chrome `echoCancellation` earpiece lock and engages [AudioEchoGuard]).
  bool get isWebAndroidSpeakerWorkaroundActive =>
      shouldBypassWebVoiceProcessing(
        isWeb: isWebOverride ?? kIsWeb,
        platform: platformOverride ?? defaultTargetPlatform,
        speakerphoneEnabled: settings_.speakerphoneEnabled,
        webBrowserSpeakerFix: settings_.webBrowserSpeakerFix,
      );

  /// Whether browser/hardware AEC + NS + AGC should be requested on the mic.
  bool get useVoiceProcessing => !isWebAndroidSpeakerWorkaroundActive;

  /// Live model used by the next connection (user-selectable).
  String get model => settings_.transportMode == LiveTransportMode.livekit
      ? settings_.livekitModel
      : settings_.model;

  /// The API key the current client/controller were built with (in-memory
  /// only, never logged). `null` when no client exists. Exposed so tests
  /// can prove a key change rebuilds the client instead of silently
  /// reusing the stale one.
  String? get clientApiKey => _clientApiKey;

  /// Test seam: the package controller created for the current key.
  @visibleForTesting
  GeminiLiveSessionController? get controllerForTest => _controller;

  /// Test seam: the LiveKit transport instance.
  @visibleForTesting
  LiveKitTransport get livekitTransportForTest => _livekit;

  /// Test seam: outgoing PCM echo gate active during Chrome Android playback.
  @visibleForTesting
  AudioEchoGuard get echoGuardForTest => _echoGuard;

  /// Test seam: local adaptive VAD silence gate active on WebSocket mode.
  @visibleForTesting
  LocalVadSilenceGate get vadGateForTest => _vadGate;

  /// Active network data efficiency profile (`dataSaver`, `balanced`, `highQuality`).
  NetworkDataProfile get dataProfile => settings_.dataProfile;

  /// Chronological transcript from the active transport.
  List<LiveTranscriptItem> get transcripts => switch (settings_.transportMode) {
    LiveTransportMode.livekit => _livekit.transcripts,
    LiveTransportMode.webrtc => _webrtc.transcripts,
    LiveTransportMode.websocket => _controller?.transcripts ?? const [],
  };

  /// Persistent local history store of archived and active conversations.
  ConversationHistoryStore get history => _history;

  LiveAudioService get audio => audio_;

  // ---------------------------------------------------------------------
  // Session lifecycle
  // ---------------------------------------------------------------------

  /// Opens a live session. Returns a user-facing error message, or null
  /// on success. Mic permission is requested BEFORE the WebSocket
  /// handshake so the permission dialog is not racing the connection.
  Future<String?> start() async {
    if (isConnected || isConnecting || _isStarting) return null;
    if (settings_.transportMode == LiveTransportMode.livekit) {
      return _startLiveKit();
    }
    if (settings_.transportMode == LiveTransportMode.webrtc) {
      return _startWebRtc();
    }
    final clientKey = _effectiveClientKey();
    if (clientKey == null) {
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
    _vadGate.setProfile(settings_.dataProfile.webSocketConfig);
    _vadGate.reset();
    _coalescer.setCoalesceFrames(
      settings_.dataProfile.webSocketConfig.coalesceFrames,
    );
    _coalescer.clear();
    _diagnostics.resetSessionMetrics();
    _diagnostics.setNetworkProfileLabel(settings_.dataProfile.label);
    _diagnostics.setTransportMode(LiveTransportMode.websocket);

    try {
      final needsRebuild =
          _clientApiKey != clientKey ||
          _controller == null ||
          _needsFreshController ||
          (_controller?.latestSessionHandle?.isNotEmpty ?? false);

      _setError(null);
      _setUiState(LiveSessionUiState.connecting);
      // Warm up audio output & native audio routing inside the user's tap
      // gesture before async permission/network prompts suspend gesture trust.
      unawaited(audio_.setSpeakerphoneOn(settings_.speakerphoneEnabled));
      unawaited(audio_.prepareForSession());

      final micGranted = await audio_.ensureMicPermission();
      if (generation != _sessionGeneration || _isStopping) return null;
      if (!micGranted) {
        final msg =
            audio_.lastMicPermissionError ??
            'Permission micro refusée. Activez-la dans les réglages.';
        _setError(msg);
        _setUiState(LiveSessionUiState.error);
        return msg;
      }

      // Archive any prior session's transcript before rebuilding or clearing
      // for a new manual start; auto-reconnect keeps the same controller.
      await _archiveActiveConversation();
      if (generation != _sessionGeneration || _isStopping) return null;

      if (needsRebuild || _controller == null) {
        // Manual starts must never reuse a stale session resumption handle
        // from an earlier failed/closed/reconfigured session.
        _rebuildClient(clientKey);
      } else {
        _controller!.clearHistory();
      }
      _needsFreshController = false;
      _lastCloseCode = null;
      _lastCloseReason = null;
      _lastCloseErrorMessage = null;
      final controller = _controller!;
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
                // LiveService invokes onOpen before setupComplete arrives; stay
                // in `connecting` (or `reconnecting`) until the server confirms
                // setup so rejected setups do not flash a false "listening" UI.
                _errorMessage = null;
                notifyListeners();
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
                _diagnostics.recordError(
                  'ws',
                  'Erreur transport WebSocket (${e.runtimeType}).',
                );
                if (controller.isReconnecting) return;
                final msg =
                    _lastCloseErrorMessage ??
                    'Erreur de session. Vérifiez la clé API et le réseau, '
                        'puis relancez la conversation.';
                _setUiState(LiveSessionUiState.error);
                _setError(msg);
              },
              onClose: (code, reason) {
                if (generation != _sessionGeneration ||
                    _isStopping ||
                    !identical(_controller, controller)) {
                  return;
                }
                final safeReason = sanitizeSensitiveMessage(reason ?? '')
                    .replaceAll(RegExp(r'\s+'), ' ')
                    .trim();
                _lastCloseCode = code;
                _lastCloseReason = safeReason.isEmpty ? null : safeReason;
                debugPrint(
                  'Live closed: code=$code${safeReason.isEmpty ? '' : ' reason=$safeReason'}',
                );

                final fatal = isNonRetryableWsClose(code, safeReason);
                final formatted = formatWsCloseMessage(code, safeReason);

                // The controller runs _handleClose() before invoking onClose,
                // so isReconnecting is already true if a retry is scheduled.
                if (fatal) {
                  _lastCloseErrorMessage = formatted;
                  _needsFreshController = true;
                  _wasReconnecting = false;
                  _diagnostics.markSessionEnded();
                  _diagnostics.recordError('ws', formatted);
                  if (controller.isReconnecting) {
                    unawaited(controller.disconnect());
                  }
                  unawaited(_stopAudioQuietly());
                  _setError(formatted);
                  _setUiState(LiveSessionUiState.error);
                  return;
                }

                if (controller.isReconnecting) {
                  _wasReconnecting = true;
                  _diagnostics.incrementReconnects();
                  _diagnostics.recordError(
                    'ws',
                    'Reconnexion WebSocket (code ${code ?? "?"})'
                        '${safeReason.isEmpty ? "" : " : $safeReason"}',
                  );
                  notifyListeners();
                  return;
                }

                if (controller.state == LiveSessionState.disconnected &&
                    !controller.isConnected) {
                  _lastCloseErrorMessage = formatted;
                  _needsFreshController = true;
                  _diagnostics.markSessionEnded();
                  _diagnostics.recordError('ws', formatted);
                  unawaited(_stopAudioQuietly());
                  _setError(formatted);
                  _setUiState(LiveSessionUiState.error);
                }
              },
            ),
          ),
        );
      } catch (e) {
        if (generation != _sessionGeneration || _isStopping) return null;
        debugPrint('Connect failed (${e.runtimeType})');
        _needsFreshController = true;
        final closeError = _lastCloseErrorMessage;
        final msg = closeError ??
            ((e is TimeoutException ||
                    e.runtimeType.toString() == 'TimeoutException')
                ? 'Délai dépassé lors de la connexion à Gemini Live (10 s). '
                    'Vérifiez votre réseau, le modèle et la clé API.'
                : 'Connexion impossible. Vérifiez votre réseau et votre clé API.');
        if (closeError == null) {
          _diagnostics.recordError('ws', msg);
        }
        _setError(msg);
        _setUiState(LiveSessionUiState.error);
        return msg;
      }

      if (generation != _sessionGeneration ||
          _isStopping ||
          !identical(_controller, controller)) {
        return null;
      }

      // Outgoing: mic PCM (16 kHz, mono) -> controller -> Gemini.
      final micVoiceProcessing = useVoiceProcessing;
      _activeMicVoiceProcessing = micVoiceProcessing;
      _echoGuard.reset();
      final micError = await audio_.startMic(
        (chunk) => _forwardMicChunk(chunk, controller, generation),
        useVoiceProcessing: micVoiceProcessing,
      );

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
          if (isWebAndroidSpeakerWorkaroundActive) {
            _echoGuard.notifyModelAudio(amplitude: pcmAmplitude(pcm));
          }
          audio_.playPcmChunk(pcm);
        },
        onError: (Object e) =>
            debugPrint('Incoming audio error (${e.runtimeType})'),
        cancelOnError: false,
      );

      _diagnostics.markSessionStarted();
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
    if (!settings_.serverBackendConfigured &&
        !settings_.hasRemoteBackend &&
        _normalizedKey(settings_.effectiveApiKey) == null) {
      const msg = 'Aucune clé API configurée. Ouvrez les paramètres.';
      _setError(msg);
      _setUiState(LiveSessionUiState.error);
      return msg;
    }

    if (!GeminiInteractionService.allowedModels.contains(settings_.model)) {
      final msg =
          'Le modèle ${settings_.model} utilise WebSocket. Sélectionnez '
          'gemini-live-1 ou gemini-live-duplex-1 pour WebRTC.';
      _diagnostics.recordError('model', msg);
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
      unawaited(audio_.setSpeakerphoneOn(settings_.speakerphoneEnabled));
      unawaited(_webrtc.setSpeakerphoneOn(settings_.speakerphoneEnabled));
      unawaited(audio_.prepareForSession());

      final micGranted = await audio_.ensureMicPermission();
      if (generation != _sessionGeneration || _isStopping) return null;
      if (!micGranted) {
        final msg =
            audio_.lastMicPermissionError ??
            'Permission micro refusée. Activez-la dans les réglages.';
        _diagnostics.setMicTrackPhase(MediaTrackPhase.error);
        _diagnostics.recordError('mic', msg);
        _setError(msg);
        _setUiState(LiveSessionUiState.error);
        return msg;
      }

      await _archiveActiveConversation();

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

  Future<String?> _startLiveKit() async {
    if (!LiveKitModelCatalog.isAllowed(settings_.livekitModel)) {
      final msg =
          'Modèle LiveKit non autorisé (${settings_.livekitModel}). '
          'Choisissez exclusivement gemini-4-live ou gemini-3.8-live.';
      _diagnostics.recordError('model', msg);
      _setError(msg);
      _setUiState(LiveSessionUiState.error);
      return msg;
    }

    final generation = ++_sessionGeneration;
    _isStarting = true;
    _isStopping = false;
    _wasReconnecting = false;
    _diagnostics.setTransportMode(LiveTransportMode.livekit);

    try {
      _setError(null);
      _setUiState(LiveSessionUiState.connecting);

      // LiveKit owns microphone capture and remote audio playback exclusively.
      // Only verify OS microphone permission here; never start `record` or
      // initialize SoLoud so audio focus and mic hardware are never duplicated.
      final isWeb = isWebOverride ?? kIsWeb;
      final micGranted = await audio_.ensureMicPermission();
      if (generation != _sessionGeneration || _isStopping) return null;
      if (!micGranted && !isWeb) {
        final msg =
            audio_.lastMicPermissionError ??
            'Permission micro refusée. Activez-la dans les réglages.';
        _diagnostics.setMicTrackPhase(MediaTrackPhase.error);
        _diagnostics.recordError('mic', msg);
        _setError(msg);
        _setUiState(LiveSessionUiState.error);
        return msg;
      }

      var enableMic = micGranted;
      String? webNoMicNotice;
      if (!micGranted && isWeb) {
        enableMic = false;
        webNoMicNotice = _buildLiveKitWebNoMicNotice(
          audio_.lastMicPermissionError,
        );
        _diagnostics.setMicTrackPhase(MediaTrackPhase.inactive);
        _diagnostics.recordError('mic', webNoMicNotice);
      }

      await _archiveActiveConversation();
      if (generation != _sessionGeneration || _isStopping) return null;

      var error = await _livekit.connect(
        model: settings_.livekitModel,
        voice: settings_.voice,
        language: settings_.language,
        systemInstruction: settings_.systemInstruction,
        agentName: settings_.livekitAgentName,
        tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
        tokenEndpointUrl: '',
        devTokenServerId: settings_.effectiveLivekitDevTokenServerId,
        dataProfile: settings_.dataProfile,
        speakerphoneEnabled: settings_.speakerphoneEnabled,
        useVoiceProcessing: useVoiceProcessing,
        enableMicrophone: enableMic,
      );
      if (generation != _sessionGeneration || _isStopping) {
        await _livekit.disconnect();
        return null;
      }
      if (isWeb &&
          enableMic &&
          error != null &&
          _looksLikeMicAcquisitionError(error)) {
        enableMic = false;
        webNoMicNotice = _buildLiveKitWebNoMicNotice(error);
        _diagnostics.setMicTrackPhase(MediaTrackPhase.inactive);
        _diagnostics.recordError('mic', webNoMicNotice);
        error = await _livekit.connect(
          model: settings_.livekitModel,
          voice: settings_.voice,
          language: settings_.language,
          systemInstruction: settings_.systemInstruction,
          agentName: settings_.livekitAgentName,
          tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
          tokenEndpointUrl: '',
          devTokenServerId: settings_.effectiveLivekitDevTokenServerId,
          dataProfile: settings_.dataProfile,
          speakerphoneEnabled: settings_.speakerphoneEnabled,
          useVoiceProcessing: useVoiceProcessing,
          enableMicrophone: false,
        );
        if (generation != _sessionGeneration || _isStopping) {
          await _livekit.disconnect();
          return null;
        }
      }
      if (error != null) {
        _setError(error);
        _setUiState(LiveSessionUiState.error);
        return error;
      }
      _setUiState(LiveSessionUiState.listening);
      if (webNoMicNotice != null) {
        _setError(webNoMicNotice);
      }
      return null;
    } finally {
      if (generation == _sessionGeneration) {
        _isStarting = false;
      }
    }
  }

  static String _buildLiveKitWebNoMicNotice(String? reason) {
    final lower = (reason ?? '').toLowerCase();
    if (lower.contains('aucun micro') || lower.contains('notfound')) {
      return 'Aucun micro détecté · Mode texte + audio actif.';
    }
    return 'Micro bloqué dans cet environnement · Mode texte + audio actif. Ouvrez dans un nouvel onglet pour parler.';
  }

  static bool _looksLikeMicAcquisitionError(String error) {
    final lower = error.toLowerCase();
    return lower.contains('notallowed') ||
        lower.contains('notfound') ||
        lower.contains('getusermedia') ||
        lower.contains('mediadevices') ||
        lower.contains('permission denied') ||
        lower.contains('permission dismissed') ||
        lower.contains('microphone') ||
        lower.contains('trackstart');
  }

  Future<void> setSpeakerphoneOn(bool enabled) async {
    await settings_.setSpeakerphoneEnabled(enabled);
    await Future.wait([
      if (settings_.transportMode == LiveTransportMode.livekit)
        _livekit.setSpeakerphoneOn(enabled)
      else ...[
        audio_.setSpeakerphoneOn(enabled),
        _webrtc.setSpeakerphoneOn(enabled),
      ],
    ]);
    await _restartWsMicIfVoiceProcessingChanged();
  }

  void _forwardMicChunk(
    Uint8List chunk,
    GeminiLiveSessionController controller,
    int generation,
  ) {
    if (generation != _sessionGeneration ||
        _isStopping ||
        !identical(_controller, controller)) {
      return;
    }
    // Chrome Android speaker workaround: drop echo-gated frames outright
    // instead of allocating and transmitting zeroed Base64 PCM over WebSocket.
    if (_echoGuard.shouldSuppressOutgoing(
      enabled: isWebAndroidSpeakerWorkaroundActive,
      modelSpeaking: controller.isModelSpeaking,
    )) {
      final pending = _coalescer.flush();
      if (pending != null) {
        _sendAudioBytes(controller, pending);
      }
      _wsBandwidth.recordSavedSilence(chunk.length);
      return;
    }

    final decision = _vadGate.processChunk(
      chunk,
      modelSpeaking: controller.isModelSpeaking,
    );
    if (decision.suppressedPcmBytes > 0) {
      // Flush any trailing coalesced frame cleanly on silence transition.
      final pending = _coalescer.flush();
      if (pending != null) {
        _sendAudioBytes(controller, pending);
      }
      if (decision.endedUtterance &&
          controller.isConnected &&
          !controller.isReconnecting) {
        _sendAudioStreamEndSafely(controller);
      }
      _wsBandwidth.recordSavedSilence(decision.suppressedPcmBytes);
      return;
    }

    if (decision.isOnset) {
      // Flush pre-roll + first speech frame as ONE contiguous PCM packet so
      // speech onset and barge-in avoid 4x burst headers and TCP spikes on
      // constrained mobile links while adding zero latency.
      final onsetBatch = coalescePcmChunks(decision.chunksToSend);
      if (onsetBatch != null) {
        _sendAudioBytes(controller, onsetBatch);
      }
      return;
    }

    for (final frame in decision.chunksToSend) {
      final ready = _coalescer.add(frame);
      if (ready != null) {
        _sendAudioBytes(controller, ready);
      }
    }
  }

  /// UTF-8 size of `{"realtimeInput":{"audioStreamEnd":true}}`.
  static const int _audioStreamEndJsonBytes = 41;

  void _sendAudioStreamEndSafely(GeminiLiveSessionController controller) {
    final session = controller.session;
    if (session == null) return;
    try {
      session.sendAudioStreamEnd();
      _wsBandwidth.recordControlSent(
        BandwidthMeter.estimateJsonWireBytes(
          _audioStreamEndJsonBytes,
          isOutgoing: true,
        ),
      );
    } catch (e) {
      debugPrint('audioStreamEnd failed (${e.runtimeType})');
    }
  }

  void _sendAudioBytes(
    GeminiLiveSessionController controller,
    Uint8List pcmBytes,
  ) {
    _wsBandwidth.recordSent(
      BandwidthMeter.estimateWebSocketWireBytes(
        pcmBytes.length,
        isOutgoing: true,
      ),
    );
    controller.sendRealtimeAudio(pcmBytes);
  }

  Future<void> _restartWsMicIfVoiceProcessingChanged() async {
    if (settings_.transportMode != LiveTransportMode.websocket ||
        !isConnected ||
        _isStopping) {
      return;
    }
    final controller = _controller;
    if (controller == null) return;
    final nextVoiceProcessing = useVoiceProcessing;
    if (nextVoiceProcessing == _activeMicVoiceProcessing) return;

    final generation = _sessionGeneration;
    await audio_.stopMic();
    if (generation != _sessionGeneration ||
        _isStopping ||
        !identical(_controller, controller) ||
        !isConnected) {
      return;
    }
    _activeMicVoiceProcessing = nextVoiceProcessing;
    if (nextVoiceProcessing) {
      _echoGuard.reset();
    }
    final micError = await audio_.startMic(
      (chunk) => _forwardMicChunk(chunk, controller, generation),
      useVoiceProcessing: nextVoiceProcessing,
    );
    if (micError != null && generation == _sessionGeneration && !_isStopping) {
      _setError(micError);
    }
  }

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
  Future<void> stop({bool archiveHistory = true}) async {
    _sessionGeneration++;
    _isStarting = false;
    _isStopping = true;
    _wasReconnecting = false;
    _stopWsStatsPolling();
    await _incomingAudioSub?.cancel();
    _incomingAudioSub = null;
    if (settings_.transportMode != LiveTransportMode.livekit ||
        audio_.isRecording) {
      await audio_.stopMic();
      await audio_.stopPlayback();
    }
    try {
      await _livekit.disconnect();
    } catch (_) {
      // LiveKit already closed.
    }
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
    _activeMicVoiceProcessing = true;
    _echoGuard.reset();
    _vadGate.clearBuffer();
    _coalescer.clear();
    _diagnostics.markSessionEnded();
    if (archiveHistory) {
      await _syncCurrentConversationToHistory(flushNow: true);
    }
    if (!_disposed) {
      _setUiState(LiveSessionUiState.disconnected);
    }
  }

  /// Archives the current conversation (if non-empty) into [history], stops any
  /// active session, clears active transcripts/errors, and resets to a fresh
  /// idle chat ready for the user.
  ///
  /// Returns `true` when an existing conversation with messages was archived.
  Future<bool> startNewChat() async {
    final hadMessages = transcripts.isNotEmpty;
    await _archiveActiveConversation();
    if (isConnected || isConnecting) {
      await stop(archiveHistory: false);
    }
    _controller?.clearHistory();
    _webrtc.clearTranscripts();
    _livekit.clearTranscripts();
    _activeConversationId = null;
    _activeConversationCreatedAt = null;
    _diagnostics.clearErrors();
    clearError();
    if (_uiState != LiveSessionUiState.disconnected) {
      _setUiState(LiveSessionUiState.disconnected);
    } else {
      notifyListeners();
    }
    return hadMessages;
  }

  /// Deletes a saved conversation from [history]. If it corresponds to the
  /// currently displayed idle transcript, clears the active transcript too.
  Future<void> deleteSavedConversation(String id) async {
    final isCurrent = id == _activeConversationId;
    await _history.deleteRecord(id);
    if (isCurrent) {
      _activeConversationId = null;
      _activeConversationCreatedAt = null;
      if (!isConnected && !isConnecting) {
        _controller?.clearHistory();
        _webrtc.clearTranscripts();
        _livekit.clearTranscripts();
        notifyListeners();
      }
    }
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
    if (settings_.transportMode == LiveTransportMode.livekit) {
      unawaited(
        _livekit
            .sendText(text)
            .then((ok) {
              if (!ok) {
                _setError(
                  'Impossible d’envoyer le message sur le flux texte LiveKit.',
                );
              }
            })
            .catchError((Object e) {
              debugPrint('LiveKit sendText failed (${e.runtimeType})');
              _setError('Impossible d’envoyer le message.');
            }),
      );
      return true;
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
      final utf8Len = utf8.encode(text).length + 64; // JSON turn wrapper estimate.
      _wsBandwidth.recordControlSent(
        BandwidthMeter.estimateJsonWireBytes(utf8Len, isOutgoing: true),
      );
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
      _echoGuard.reset();
      _vadGate.clearBuffer();
      _interruptionPulse.value++;
    }
    _wasInterrupted = interruptedNow;
    if (controller.isModelSpeaking && isWebAndroidSpeakerWorkaroundActive) {
      _echoGuard.notifyModelSpeaking(true);
    }

    // Detect exhausted automatic reconnection attempts so the UI never
    // silently stays disconnected after displaying a reconnect notice.
    final reconnectingNow = controller.isReconnecting;
    if (_wasReconnecting &&
        !reconnectingNow &&
        !controller.isConnected &&
        !_isStopping &&
        _uiState != LiveSessionUiState.disconnected &&
        _uiState != LiveSessionUiState.error) {
      _needsFreshController = true;
      final detail = _lastCloseCode != null
          ? ' (${formatWsCloseMessage(_lastCloseCode, _lastCloseReason)})'
          : '';
      _errorMessage =
          'La reconnexion a échoué après plusieurs tentatives$detail';
      _diagnostics.recordError('ws', _errorMessage!);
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
      if (transcripts.isNotEmpty) {
        unawaited(_syncCurrentConversationToHistory(flushNow: false));
      }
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

  String? _effectiveClientKey() {
    if (settings_.serverBackendConfigured &&
        settings_.serverBackendBaseUri != null) {
      return _serverProxyClientSentinel;
    }
    return _normalizedKey(settings_.apiKey);
  }

  static String _buildProxyWsUrl(Uri apiBase) {
    final wsScheme = apiBase.scheme == 'https' ? 'wss' : 'ws';
    final cleanPath = apiBase.path.replaceAll(RegExp(r'/+$'), '');
    return apiBase
        .replace(
          scheme: wsScheme,
          path: '$cleanPath/ws',
          query: '',
          fragment: '',
        )
        .toString();
  }

  void _rebuildClient(String clientKey) {
    _teardownClient();
    final useServerProxy =
        clientKey == _serverProxyClientSentinel &&
        settings_.serverBackendBaseUri != null;
    final service = LiveService(
      apiKey: useServerProxy ? '' : clientKey,
      httpOptions: useServerProxy
          ? HttpOptions(
              baseUrl: _buildProxyWsUrl(settings_.serverBackendBaseUri!),
            )
          : null,
      connector: buildWsTransportConnector(
        policyProvider: () =>
            settings_.dataProfile.webSocketConfig.compressionPolicy,
        onNegotiated: ({required requested, required accepted}) {
          final acceptedLabel = accepted.trim().isEmpty
              ? 'aucune (refusée/ignorée)'
              : accepted.trim();
          _diagnostics.setWsCompressionStatus(
            policyLabel:
                settings_.dataProfile.webSocketConfig.compressionPolicy.label,
            negotiatedExtensions: acceptedLabel,
          );
        },
      ),
    );
    _clientApiKey = clientKey;
    _controller = GeminiLiveSessionController(
      liveService: service,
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
    _clientApiKey = null;
    _wasInterrupted = false;
    _wasReconnecting = false;
    _needsFreshController = false;
    _lastCloseCode = null;
    _lastCloseReason = null;
    _lastCloseErrorMessage = null;
    _lastSignature = null;
  }

  void _onLiveKitChanged() {
    if (settings_.transportMode != LiveTransportMode.livekit || _isStopping) {
      return;
    }
    if (_livekit.isReconnecting &&
        _uiState != LiveSessionUiState.disconnected &&
        _uiState != LiveSessionUiState.error) {
      _uiState = LiveSessionUiState.reconnecting;
    } else if (_livekit.isConnected && _uiState != LiveSessionUiState.error) {
      final mapped = switch (_livekit.agentState) {
        LiveKitAgentState.speaking => LiveSessionUiState.modelSpeaking,
        LiveKitAgentState.thinking => LiveSessionUiState.thinking,
        LiveKitAgentState.listening ||
        LiveKitAgentState.initializing ||
        LiveKitAgentState.idle => LiveSessionUiState.listening,
      };
      _uiState = mapped;
    } else if (!_livekit.isConnected &&
        !_livekit.isReconnecting &&
        (_uiState == LiveSessionUiState.listening ||
            _uiState == LiveSessionUiState.thinking ||
            _uiState == LiveSessionUiState.modelSpeaking ||
            _uiState == LiveSessionUiState.reconnecting)) {
      _uiState = LiveSessionUiState.disconnected;
    }

    final items = _livekit.transcripts;
    final last = items.isEmpty ? null : items.last;
    final signature = Object.hash(
      _uiState,
      _livekit.isConnected,
      _livekit.isReconnecting,
      _livekit.reconnectAttempt,
      _livekit.agentState,
      items.length,
      last?.role,
      last?.text,
    );
    if (signature != _lastLivekitSignature) {
      _lastLivekitSignature = signature;
      if (items.isNotEmpty) {
        unawaited(_syncCurrentConversationToHistory(flushNow: false));
      }
      notifyListeners();
    }
  }

  void _onLiveKitFatalError(String message) {
    if (_isStopping) return;
    _setError(message);
    _setUiState(LiveSessionUiState.error);
  }

  void _onLiveKitInterruption() {
    if (_disposed || _isStopping) return;
    _interruptionPulse.value++;
  }

  void _onWebRtcChanged() {
    if (settings_.transportMode != LiveTransportMode.webrtc || _isStopping) {
      return;
    }
    if (_webrtc.isReconnecting &&
        _uiState != LiveSessionUiState.disconnected &&
        _uiState != LiveSessionUiState.error) {
      _uiState = LiveSessionUiState.reconnecting;
    } else if (_webrtc.isConnected &&
        (_uiState == LiveSessionUiState.connecting ||
            _uiState == LiveSessionUiState.reconnecting)) {
      _uiState = LiveSessionUiState.listening;
    } else if (!_webrtc.isConnected &&
        !_webrtc.isReconnecting &&
        (_uiState == LiveSessionUiState.listening ||
            _uiState == LiveSessionUiState.thinking ||
            _uiState == LiveSessionUiState.modelSpeaking ||
            _uiState == LiveSessionUiState.reconnecting)) {
      _uiState = LiveSessionUiState.disconnected;
    }

    final items = _webrtc.transcripts;
    final last = items.isEmpty ? null : items.last;
    final signature = Object.hash(
      _uiState,
      _webrtc.isConnected,
      _webrtc.isReconnecting,
      _webrtc.reconnectAttempt,
      items.length,
      last?.role,
      last?.text,
    );
    if (signature != _lastWebRtcSignature) {
      _lastWebRtcSignature = signature;
      if (items.isNotEmpty) {
        unawaited(_syncCurrentConversationToHistory(flushNow: false));
      }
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
    final nextModel = settings_.model;
    final nextLivekitModel = settings_.livekitModel;
    final nextLivekitConfig = _livekitConfigSignature(settings_);
    final nextSpeakerphone = settings_.speakerphoneEnabled;
    final nextWebFix = settings_.webBrowserSpeakerFix;
    final nextDataProfile = settings_.dataProfile;
    final transportChanged = nextTransport != _lastTransportMode;
    final modelChanged = nextModel != _lastModel;
    final livekitModelChanged = nextLivekitModel != _lastLivekitModel;
    final livekitConfigChanged = nextLivekitConfig != _lastLivekitConfigKey;
    final dataProfileChanged = nextDataProfile != _lastDataProfile;
    final audioRoutingChanged =
        nextSpeakerphone != _lastSpeakerphoneOn ||
        nextWebFix != _lastWebBrowserSpeakerFix;

    if (transportChanged) {
      _lastTransportMode = nextTransport;
      _diagnostics.setTransportMode(nextTransport);
    }
    if (modelChanged) {
      _lastModel = nextModel;
    }
    if (livekitModelChanged) {
      _lastLivekitModel = nextLivekitModel;
    }
    if (livekitConfigChanged) {
      _lastLivekitConfigKey = nextLivekitConfig;
    }
    if (dataProfileChanged) {
      _lastDataProfile = nextDataProfile;
      _vadGate.setProfile(nextDataProfile.webSocketConfig);
      _coalescer.setCoalesceFrames(
        nextDataProfile.webSocketConfig.coalesceFrames,
      );
      _diagnostics.setNetworkProfileLabel(nextDataProfile.label);
      _diagnostics.setWsCompressionStatus(
        policyLabel: nextDataProfile.webSocketConfig.compressionPolicy.label,
      );
      unawaited(_webrtc.setDataProfile(nextDataProfile));
      unawaited(_livekit.setDataProfile(nextDataProfile));
    }
    if (audioRoutingChanged) {
      _lastSpeakerphoneOn = nextSpeakerphone;
      _lastWebBrowserSpeakerFix = nextWebFix;
      if (settings_.transportMode == LiveTransportMode.livekit) {
        unawaited(_livekit.setSpeakerphoneOn(nextSpeakerphone));
      } else {
        unawaited(audio_.setSpeakerphoneOn(nextSpeakerphone));
        unawaited(_webrtc.setSpeakerphoneOn(nextSpeakerphone));
      }
      if (isConnected &&
          settings_.transportMode == LiveTransportMode.websocket) {
        unawaited(_restartWsMicIfVoiceProcessingChanged());
      }
    }

    if (transportChanged ||
        modelChanged ||
        livekitModelChanged ||
        livekitConfigChanged) {
      _needsFreshController = true;
      if (_uiState == LiveSessionUiState.error || _errorMessage != null) {
        _errorMessage = null;
        if (_uiState == LiveSessionUiState.error) {
          _uiState = LiveSessionUiState.disconnected;
        }
        _diagnostics.clearErrors();
      }
      if (isConnected || isConnecting) {
        unawaited(stop());
      }
    }

    final key = _effectiveClientKey();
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
            final utf8Len = utf8.encode(nextInstruction).length + 64;
            _wsBandwidth.recordControlSent(
              BandwidthMeter.estimateJsonWireBytes(utf8Len, isOutgoing: true),
            );
            controller.sendContextUpdate(systemInstruction: nextInstruction);
          } catch (e) {
            debugPrint('Context update failed (${e.runtimeType})');
          }
        }
      }
      if (audioRoutingChanged ||
          (!transportChanged && !modelChanged) ||
          (!isConnected && !isConnecting)) {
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
    if (_disposed || generation != _keyGeneration) return; // superseded/disposed
    _teardownClient();
    if (key != null) _rebuildClient(key);
    _errorMessage = null;
    if (_uiState == LiveSessionUiState.error) {
      _uiState = LiveSessionUiState.disconnected;
    }
    _diagnostics.clearErrors();
    notifyListeners();
  }

  Future<void> _archiveActiveConversation() async {
    await _syncCurrentConversationToHistory(flushNow: true);
    _activeConversationId = null;
    _activeConversationCreatedAt = null;
  }

  Future<void> _syncCurrentConversationToHistory({
    required bool flushNow,
  }) async {
    if (transcripts.isEmpty) return;

    if (!flushNow) {
      // Debounce encrypted history persistence so rapid live transcripts do
      // not repeatedly serialize/encrypt up to 120 KB via Android Keystore
      // every half-second during active audio streaming.
      _historySyncTimer?.cancel();
      _historySyncTimer = Timer(const Duration(seconds: 4), () {
        _historySyncTimer = null;
        if (_disposed) return;
        unawaited(_writeCurrentConversationSnapshot(persist: true));
      });
      return;
    }

    _historySyncTimer?.cancel();
    _historySyncTimer = null;
    _historyFlushTimer?.cancel();
    _historyFlushTimer = null;
    await _writeCurrentConversationSnapshot(persist: true);
  }

  Future<void> _writeCurrentConversationSnapshot({
    required bool persist,
  }) async {
    final items = transcripts;
    if (items.isEmpty) return;

    final now = DateTime.now();
    _activeConversationCreatedAt ??= items.first.timestamp;
    _activeConversationId ??=
        'conv-${now.microsecondsSinceEpoch}-${_conversationCounter++}';

    final messages = <ConversationMessage>[
      for (final item in items)
        if (item.text.trim().isNotEmpty)
          ConversationMessage.fromLiveTranscriptItem(item),
    ];
    if (messages.isEmpty) return;

    final record = ConversationRecord(
      id: _activeConversationId!,
      title: ConversationRecord.deriveTitle(messages),
      createdAt: _activeConversationCreatedAt!,
      updatedAt: now,
      model: model,
      transport: settings_.transportMode.name,
      messages: List.unmodifiable(messages),
    );
    await _history.saveRecord(record, persist: persist);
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
    _disposed = true;
    _sessionGeneration++;
    _isStarting = false;
    _isStopping = true;
    _historySyncTimer?.cancel();
    _historySyncTimer = null;
    _historyFlushTimer?.cancel();
    _historyFlushTimer = null;
    _stopWsStatsPolling();
    settings_.removeListener(_onSettingsChanged);
    _webrtc.removeListener(_onWebRtcChanged);
    _livekit.removeListener(_onLiveKitChanged);
    if (_ownsLiveKit) {
      _livekit.dispose();
    }
    if (_ownsWebRtc) {
      _webrtc.dispose();
    }
    if (_ownsBackend) {
      unawaited(_backend.dispose());
    }
    if (_ownsHistory) {
      _history.dispose();
    }
    _teardownClient();
    if (_ownsDiagnostics) {
      _diagnostics.dispose();
    }
    _interruptionPulse.dispose();
    super.dispose();
  }
}
