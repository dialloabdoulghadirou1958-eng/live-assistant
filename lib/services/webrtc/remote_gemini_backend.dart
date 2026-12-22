import 'dart:convert';

import 'package:http/http.dart' as http;

import 'gemini_backend_client.dart';
import 'gemini_connection_state.dart';
import 'gemini_diagnostics.dart';
import 'gemini_interaction_service.dart';

/// Remote HTTPS implementation of [GeminiBackendClient] designed for future
/// production deployments where a trusted backend holds `GEMINI_API_KEY` and
/// returns only interaction IDs + short-lived ephemeral `auth_tokens/...`.
///
/// Expected JSON routes on [baseUri]:
/// - `POST   {baseUri}/session` -> `{ interaction_id, model, auth_token, expire_time, ice_servers? }`
/// - `POST   {baseUri}/token`   -> `{ auth_token, expire_time, name? }`
/// - `DELETE {baseUri}/token`   -> HTTP 200/204
class RemoteGeminiBackend implements GeminiBackendClient {
  RemoteGeminiBackend({
    required this.baseUri,
    this.authHeaderProvider,
    http.Client? httpClient,
    this._diagnostics,
    this.timeout = const Duration(seconds: 15),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  final Uri baseUri;
  final Future<Map<String, String>> Function()? authHeaderProvider;
  final http.Client _httpClient;
  final bool _ownsClient;
  final GeminiDiagnostics? _diagnostics;
  final Duration timeout;

  BackendStatus _status = BackendStatus.stopped;

  @override
  String get backendKindLabel => 'Backend distant (HTTPS)';

  @override
  BackendStatus get status => _status;

  @override
  Future<void> start() async {
    final sw = Stopwatch()..start();
    _diagnostics?.setBackendKind(backendKindLabel);
    if (baseUri.scheme != 'https' &&
        baseUri.host != 'localhost' &&
        baseUri.host != '127.0.0.1') {
      _status = BackendStatus.error;
      _diagnostics?.setBackendStatus(BackendStatus.error);
      throw GeminiBackendException(
        'Le backend distant doit utiliser HTTPS.',
        code: 'INSECURE_BACKEND_URL',
      );
    }
    _status = BackendStatus.ready;
    sw.stop();
    _diagnostics?.setBackendStatus(
      BackendStatus.ready,
      startMs: sw.elapsedMilliseconds,
    );
  }

  @override
  Future<void> stop() async {
    _status = BackendStatus.stopped;
    _diagnostics?.setBackendStatus(BackendStatus.stopped);
  }

  Future<Map<String, String>> _headers() async {
    final extra = authHeaderProvider == null
        ? const <String, String>{}
        : await authHeaderProvider!();
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      ...extra,
    };
  }

  @override
  Future<GeminiSessionBootstrap> createSession(
    GeminiSessionRequest request,
  ) async {
    await start();
    final sw = Stopwatch()..start();
    _diagnostics?.setInteractionStatus(InteractionStatus.creating);
    _diagnostics?.setTokenStatus(TokenStatus.minting);

    final uri = baseUri.replace(
      path: '${baseUri.path.replaceAll(RegExp(r'/+$'), '')}/session',
    );
    final http.Response response;
    try {
      response = await _httpClient
          .post(
            uri,
            headers: await _headers(),
            body: jsonEncode({
              'model': request.model,
              'store': false,
              'system_instruction': request.systemInstruction,
              if (request.voice != null) 'voice': request.voice,
              if (request.languageCode != null)
                'language_code': request.languageCode,
              'token_ttl_seconds': request.tokenTtl.inSeconds,
            }),
          )
          .timeout(timeout);
    } on Exception catch (e) {
      sw.stop();
      _diagnostics?.setInteractionStatus(
        InteractionStatus.error,
        latencyMs: sw.elapsedMilliseconds,
      );
      _diagnostics?.setTokenStatus(TokenStatus.error);
      throw GeminiBackendException(
        'Backend distant inaccessible (${e.runtimeType}).',
        code: 'REMOTE_BACKEND_ERROR',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      sw.stop();
      _diagnostics?.setInteractionStatus(
        InteractionStatus.error,
        latencyMs: sw.elapsedMilliseconds,
      );
      _diagnostics?.setTokenStatus(TokenStatus.error);
      throw GeminiBackendException(
        'Échec création session backend distant (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
        code: 'HTTP_${response.statusCode}',
      );
    }

    final decoded = _decodeJsonObject(
      response.body,
      errorMessage: 'Réponse backend distant invalide.',
    );
    final id = (decoded['interaction_id'] as String?)?.trim() ?? '';
    final authToken = (decoded['auth_token'] as String?)?.trim() ?? '';
    if (id.isEmpty || authToken.isEmpty) {
      throw GeminiBackendException(
        'Réponse backend distant incomplète.',
        code: 'INVALID_REMOTE_RESPONSE',
      );
    }
    final expiresAt =
        DateTime.tryParse((decoded['expire_time'] as String?) ?? '')?.toUtc() ??
        DateTime.now().toUtc().add(request.tokenTtl);

    final rawIce = decoded['ice_servers'];
    final iceServers = rawIce is List
        ? rawIce.whereType<Map<String, dynamic>>().toList(growable: false)
        : GeminiSessionBootstrap.defaultIceServers;

    sw.stop();
    _diagnostics?.setInteractionStatus(
      InteractionStatus.active,
      latencyMs: sw.elapsedMilliseconds,
    );
    _diagnostics?.setTokenStatus(
      TokenStatus.valid,
      expiresAt: expiresAt,
      latencyMs: sw.elapsedMilliseconds,
    );

    return GeminiSessionBootstrap(
      interaction: GeminiInteractionInfo(
        id: id,
        model: (decoded['model'] as String?)?.trim() ?? request.model,
        createdAt: DateTime.now().toUtc(),
      ),
      token: GeminiEphemeralToken(
        value: authToken,
        interactionId: id,
        expiresAt: expiresAt,
        resourceName: (decoded['name'] as String?)?.trim(),
      ),
      iceServers: iceServers,
    );
  }

  @override
  Future<GeminiEphemeralToken> refreshToken({
    required String interactionId,
    Duration ttl = const Duration(minutes: 15),
  }) async {
    await start();
    final sw = Stopwatch()..start();
    _diagnostics?.setTokenStatus(TokenStatus.minting);
    final uri = baseUri.replace(
      path: '${baseUri.path.replaceAll(RegExp(r'/+$'), '')}/token',
    );
    final http.Response response;
    try {
      response = await _httpClient
          .post(
            uri,
            headers: await _headers(),
            body: jsonEncode({
              'interaction_id': interactionId,
              'token_ttl_seconds': ttl.inSeconds,
            }),
          )
          .timeout(timeout);
    } on Exception catch (e) {
      sw.stop();
      _diagnostics?.setTokenStatus(
        TokenStatus.error,
        latencyMs: sw.elapsedMilliseconds,
      );
      throw GeminiBackendException(
        'Backend distant inaccessible (${e.runtimeType}).',
        code: 'REMOTE_BACKEND_ERROR',
      );
    }
    sw.stop();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _diagnostics?.setTokenStatus(
        TokenStatus.error,
        latencyMs: sw.elapsedMilliseconds,
      );
      throw GeminiBackendException(
        'Échec renouvellement jeton backend distant (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
        code: 'HTTP_${response.statusCode}',
      );
    }
    final decoded = _decodeJsonObject(
      response.body,
      errorMessage: 'Réponse de renouvellement invalide.',
    );
    final authToken = (decoded['auth_token'] as String?)?.trim() ?? '';
    if (authToken.isEmpty) {
      throw GeminiBackendException(
        'Jeton absent dans la réponse distante.',
        code: 'MISSING_AUTH_TOKEN',
      );
    }
    final expiresAt =
        DateTime.tryParse((decoded['expire_time'] as String?) ?? '')?.toUtc() ??
        DateTime.now().toUtc().add(ttl);
    _diagnostics?.setTokenStatus(
      TokenStatus.valid,
      expiresAt: expiresAt,
      latencyMs: sw.elapsedMilliseconds,
    );
    return GeminiEphemeralToken(
      value: authToken,
      interactionId: interactionId,
      expiresAt: expiresAt,
    );
  }

  @override
  Future<bool> revokeToken(GeminiEphemeralToken token) async {
    final uri = baseUri.replace(
      path: '${baseUri.path.replaceAll(RegExp(r'/+$'), '')}/token',
    );
    try {
      final response = await _httpClient
          .delete(
            uri,
            headers: await _headers(),
            body: jsonEncode({
              'interaction_id': token.interactionId,
              'token_segment': token.tokenSegment,
            }),
          )
          .timeout(timeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        _diagnostics?.setTokenStatus(TokenStatus.revoked);
        return true;
      }
      return false;
    } on Exception {
      return false;
    }
  }

  Map<String, dynamic> _decodeJsonObject(
    String rawBody, {
    required String errorMessage,
  }) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      // Handled below with a sanitized exception.
    }
    throw GeminiBackendException(errorMessage, code: 'INVALID_REMOTE_RESPONSE');
  }

  @override
  Future<void> dispose() async {
    await stop();
    if (_ownsClient) {
      _httpClient.close();
    }
  }
}
