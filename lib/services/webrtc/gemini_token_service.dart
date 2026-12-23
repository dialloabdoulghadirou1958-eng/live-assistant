import 'dart:convert';

import 'package:http/http.dart' as http;

import 'gemini_connection_state.dart';
import 'gemini_interaction_service.dart';

/// Mints and revokes interaction-scoped ephemeral authentication tokens via
/// the official Live Interactions API (`v1beta`):
/// - `POST   /v1beta/interactions/{id}/auth_tokens`
/// - `DELETE /v1beta/interactions/{id}/auth_tokens/{token}`
///
/// Security: raw API keys and minted tokens are never logged or interpolated
/// into thrown exceptions.
class GeminiTokenService {
  GeminiTokenService({
    http.Client? httpClient,
    Uri? baseUri,
    this.timeout = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _baseUri =
           baseUri ??
           Uri.parse('https://generativelanguage.googleapis.com/v1beta'),
       _clock = clock ?? DateTime.now;

  final http.Client _httpClient;
  final bool _ownsClient;
  final Uri _baseUri;
  final Duration timeout;
  final DateTime Function() _clock;

  /// Per Google's Live Interactions API documentation: max TTL is 20 hours;
  /// default server TTL is 30 minutes.
  static const Duration maxTokenTtl = Duration(hours: 20);
  static const Duration minTokenTtl = Duration(minutes: 1);

  Future<GeminiEphemeralToken> mintToken({
    required String apiKey,
    required String interactionId,
    Duration ttl = const Duration(minutes: 15),
  }) async {
    final normalizedKey = apiKey.trim();
    if (normalizedKey.isEmpty) {
      throw GeminiBackendException(
        'Clé API manquante pour émettre le jeton temporaire.',
        code: 'MISSING_API_KEY',
      );
    }
    final safeId = interactionId.trim();
    if (safeId.isEmpty || safeId.contains('/') || safeId.contains('..')) {
      throw GeminiBackendException(
        'Identifiant d’interaction invalide.',
        code: 'INVALID_INTERACTION_ID',
      );
    }

    final clampedMs = ttl.inMilliseconds.clamp(
      minTokenTtl.inMilliseconds,
      maxTokenTtl.inMilliseconds,
    );
    final requestedExpiry = _clock().toUtc().add(
      Duration(milliseconds: clampedMs),
    );

    final uri = _baseUri.replace(
      path:
          '${_baseUri.path.replaceAll(RegExp(r'/+$'), '')}/interactions/${Uri.encodeComponent(safeId)}/auth_tokens',
    );

    http.Response response;
    try {
      response = await _httpClient
          .post(
            uri,
            headers: {
              'x-goog-api-key': normalizedKey,
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'expire_time': requestedExpiry.toIso8601String(),
            }),
          )
          .timeout(timeout);
    } on Exception catch (e) {
      throw GeminiBackendException(
        'Erreur réseau lors de l’émission du jeton (${e.runtimeType}).',
        code: 'NETWORK_ERROR',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GeminiBackendException(
        _extractSafeError(
          response.body,
          fallback:
              'Échec d’émission du jeton temporaire (HTTP ${response.statusCode}).',
        ),
        statusCode: response.statusCode,
        code: 'HTTP_${response.statusCode}',
      );
    }

    Map<String, dynamic> decoded;
    try {
      final raw = jsonDecode(response.body);
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object');
      }
      decoded = raw;
    } on FormatException {
      throw GeminiBackendException(
        'Réponse invalide lors de l’émission du jeton.',
        statusCode: response.statusCode,
        code: 'INVALID_RESPONSE',
      );
    }

    final tokenValue =
        (decoded['auth_token'] as String?)?.trim() ??
        (decoded['token'] as String?)?.trim();
    if (tokenValue == null || tokenValue.isEmpty) {
      throw GeminiBackendException(
        'Jeton temporaire absent dans la réponse serveur.',
        statusCode: response.statusCode,
        code: 'MISSING_AUTH_TOKEN',
      );
    }

    DateTime expiresAt = requestedExpiry;
    final rawExpiry = decoded['expire_time'] ?? decoded['expires_at'];
    if (rawExpiry is String && rawExpiry.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(rawExpiry.trim());
      if (parsed != null) {
        expiresAt = parsed.toUtc();
      }
    }

    return GeminiEphemeralToken(
      value: tokenValue,
      interactionId: safeId,
      expiresAt: expiresAt,
      resourceName: (decoded['name'] as String?)?.trim(),
    );
  }

  String _extractSafeError(String body, {required String fallback}) {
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

  /// Best-effort token revocation via `DELETE /v1beta/interactions/{id}/auth_tokens/{token}`.
  Future<bool> revokeToken({
    required String apiKey,
    required GeminiEphemeralToken token,
  }) async {
    final normalizedKey = apiKey.trim();
    final safeId = token.interactionId.trim();
    final segment = token.tokenSegment;
    if (normalizedKey.isEmpty ||
        safeId.isEmpty ||
        segment.isEmpty ||
        safeId.contains('/') ||
        segment.contains('/')) {
      return false;
    }

    final uri = _baseUri.replace(
      path:
          '${_baseUri.path.replaceAll(RegExp(r'/+$'), '')}/interactions/${Uri.encodeComponent(safeId)}/auth_tokens/${Uri.encodeComponent(segment)}',
    );

    try {
      final response = await _httpClient
          .delete(uri, headers: {'x-goog-api-key': normalizedKey})
          .timeout(timeout);
      return response.statusCode >= 200 && response.statusCode < 300;
    } on Exception {
      return false;
    }
  }

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }
}
