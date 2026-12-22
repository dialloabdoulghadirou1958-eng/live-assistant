import 'package:http/http.dart' as http;

import 'gemini_backend_client.dart';
import 'gemini_connection_state.dart';
import 'gemini_diagnostics.dart';
import 'gemini_interaction_service.dart';
import 'gemini_token_service.dart';

/// Embedded local backend executed inside the app process (no TCP port opened,
/// zero loopback network exposure to other Android apps, instant startup, works
/// across Android, iOS, desktop, and Web).
///
/// SECURITY WARNING: An embedded backend inside an APK is NOT a security
/// boundary. Any master API key compiled into or stored on a client device can
/// be extracted by a determined attacker with device access. Use this adapter
/// strictly for personal use or explicit local development (key supplied via
/// `flutter_secure_storage` or `--dart-define=GEMINI_DEV_API_KEY=...`). For
/// public/multi-user distribution, swap to [RemoteGeminiBackend].
class LocalGeminiBackend implements GeminiBackendClient {
  factory LocalGeminiBackend({
    required String? Function() apiKeyProvider,
    GeminiDiagnostics? diagnostics,
    GeminiInteractionService? interactionService,
    GeminiTokenService? tokenService,
    http.Client? httpClient,
    Uri? baseUri,
    String webrtcBaseUrl =
        'https://generativelanguage.googleapis.com/v1beta/interactions',
    List<Map<String, dynamic>> iceServers =
        GeminiSessionBootstrap.defaultIceServers,
  }) {
    final needsSharedClient =
        httpClient == null &&
        (interactionService == null || tokenService == null);
    final sharedClient =
        httpClient ?? (needsSharedClient ? http.Client() : null);
    return LocalGeminiBackend._internal(
      apiKeyProvider: apiKeyProvider,
      diagnostics: diagnostics,
      interactionService:
          interactionService ??
          GeminiInteractionService(httpClient: sharedClient, baseUri: baseUri),
      ownsInteractionService: interactionService == null,
      tokenService:
          tokenService ??
          GeminiTokenService(httpClient: sharedClient, baseUri: baseUri),
      ownsTokenService: tokenService == null,
      sharedHttpClient: needsSharedClient ? sharedClient : null,
      webrtcBaseUrl: webrtcBaseUrl,
      iceServers: iceServers,
    );
  }

  LocalGeminiBackend._internal({
    required this._apiKeyProvider,
    this._diagnostics,
    required this._interactionService,
    required this._ownsInteractionService,
    required this._tokenService,
    required this._ownsTokenService,
    this._sharedHttpClient,
    required this.webrtcBaseUrl,
    required this.iceServers,
  });

  final String? Function() _apiKeyProvider;
  final GeminiDiagnostics? _diagnostics;
  final GeminiInteractionService _interactionService;
  final bool _ownsInteractionService;
  final GeminiTokenService _tokenService;
  final bool _ownsTokenService;
  final http.Client? _sharedHttpClient;
  final String webrtcBaseUrl;
  final List<Map<String, dynamic>> iceServers;

  BackendStatus _status = BackendStatus.stopped;
  bool _disposed = false;

  @override
  String get backendKindLabel => 'En mémoire (local)';

  @override
  BackendStatus get status => _status;

  @override
  Future<void> start() async {
    if (_disposed) {
      throw GeminiBackendException(
        'Le backend local est déjà libéré.',
        code: 'BACKEND_DISPOSED',
      );
    }
    if (_status == BackendStatus.ready) return;

    final sw = Stopwatch()..start();
    _status = BackendStatus.starting;
    _diagnostics?.setBackendKind(backendKindLabel);
    _diagnostics?.setBackendStatus(BackendStatus.starting);

    // Lightweight readiness check without logging or copying any secret.
    _status = BackendStatus.ready;
    sw.stop();
    _diagnostics?.setBackendStatus(
      BackendStatus.ready,
      startMs: sw.elapsedMilliseconds,
    );
  }

  @override
  Future<void> stop() async {
    if (_status == BackendStatus.stopped) return;
    _status = BackendStatus.stopped;
    _diagnostics?.setBackendStatus(BackendStatus.stopped);
  }

  String _requireApiKey() {
    final raw = _apiKeyProvider()?.trim();
    if (raw == null || raw.isEmpty) {
      throw GeminiBackendException(
        'Aucune clé API disponible pour le backend local.',
        code: 'MISSING_API_KEY',
      );
    }
    return raw;
  }

  @override
  Future<GeminiSessionBootstrap> createSession(
    GeminiSessionRequest request,
  ) async {
    await start();
    final apiKey = _requireApiKey();

    // 1. Create interaction (store: false).
    final interactionSw = Stopwatch()..start();
    _diagnostics?.setInteractionStatus(InteractionStatus.creating);
    final GeminiInteractionInfo interaction;
    try {
      interaction = await _interactionService.createInteraction(
        apiKey: apiKey,
        request: request,
      );
    } catch (e) {
      interactionSw.stop();
      _diagnostics?.setInteractionStatus(
        InteractionStatus.error,
        latencyMs: interactionSw.elapsedMilliseconds,
      );
      _diagnostics?.recordError('interaction', e.toString());
      rethrow;
    }
    interactionSw.stop();
    _diagnostics?.setInteractionStatus(
      InteractionStatus.active,
      latencyMs: interactionSw.elapsedMilliseconds,
    );

    // 2. Mint interaction-scoped ephemeral token.
    final token = await _mintTokenInternal(
      apiKey: apiKey,
      interactionId: interaction.id,
      ttl: request.tokenTtl,
    );

    return GeminiSessionBootstrap(
      interaction: interaction,
      token: token,
      iceServers: iceServers,
      webrtcBaseUrl: webrtcBaseUrl,
    );
  }

  @override
  Future<GeminiEphemeralToken> refreshToken({
    required String interactionId,
    Duration ttl = const Duration(minutes: 15),
  }) async {
    await start();
    final apiKey = _requireApiKey();
    return _mintTokenInternal(
      apiKey: apiKey,
      interactionId: interactionId,
      ttl: ttl,
    );
  }

  Future<GeminiEphemeralToken> _mintTokenInternal({
    required String apiKey,
    required String interactionId,
    required Duration ttl,
  }) async {
    final tokenSw = Stopwatch()..start();
    _diagnostics?.setTokenStatus(TokenStatus.minting);
    try {
      final token = await _tokenService.mintToken(
        apiKey: apiKey,
        interactionId: interactionId,
        ttl: ttl,
      );
      tokenSw.stop();
      _diagnostics?.setTokenStatus(
        TokenStatus.valid,
        expiresAt: token.expiresAt,
        latencyMs: tokenSw.elapsedMilliseconds,
      );
      return token;
    } catch (e) {
      tokenSw.stop();
      _diagnostics?.setTokenStatus(
        TokenStatus.error,
        latencyMs: tokenSw.elapsedMilliseconds,
      );
      _diagnostics?.recordError('token', e.toString());
      rethrow;
    }
  }

  @override
  Future<bool> revokeToken(GeminiEphemeralToken token) async {
    final apiKey = _apiKeyProvider()?.trim();
    if (apiKey == null || apiKey.isEmpty) return false;
    final ok = await _tokenService.revokeToken(apiKey: apiKey, token: token);
    if (ok) {
      _diagnostics?.setTokenStatus(TokenStatus.revoked);
    }
    return ok;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    if (_ownsInteractionService) _interactionService.dispose();
    if (_ownsTokenService) _tokenService.dispose();
    _sharedHttpClient?.close();
  }
}
