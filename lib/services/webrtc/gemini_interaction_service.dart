import 'dart:convert';

import 'package:http/http.dart' as http;

import 'gemini_connection_state.dart';

/// Exception thrown when the Live Interactions API returns an error or invalid
/// payload. Error messages are always redacted and never embed API keys.
class GeminiBackendException implements Exception {
  GeminiBackendException(this.message, {this.statusCode, this.code});

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() =>
      'GeminiBackendException(statusCode: $statusCode, code: $code, '
      'message: ${sanitizeSensitiveMessage(message)})';
}

/// Official Live Interactions API (`v1beta`) interaction creator.
///
/// Calls `POST /v1beta/interactions` with `store: false` using the
/// `x-goog-api-key` header (never URL query params).
class GeminiInteractionService {
  GeminiInteractionService({
    http.Client? httpClient,
    Uri? baseUri,
    this.timeout = const Duration(seconds: 15),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _baseUri =
           baseUri ??
           Uri.parse('https://generativelanguage.googleapis.com/v1beta');

  final http.Client _httpClient;
  final bool _ownsClient;
  final Uri _baseUri;
  final Duration timeout;

  /// Models verified for Live Interactions API (`v1beta`).
  ///
  /// Note: `gemini-4-live` and `gemini-3.8-live-extended-thinking` operate
  /// over `BidiGenerateContent` WebSocket rather than `/v1beta/interactions`.
  static const Set<String> allowedModels = {
    'gemini-live-1',
    'gemini-live-duplex-1',
  };

  static const int maxSystemInstructionLength = 16000;

  Future<GeminiInteractionInfo> createInteraction({
    required String apiKey,
    required GeminiSessionRequest request,
  }) async {
    final normalizedKey = apiKey.trim();
    if (normalizedKey.isEmpty) {
      throw GeminiBackendException(
        'Clé API manquante pour créer une interaction.',
        code: 'MISSING_API_KEY',
      );
    }
    final model = request.model.trim();
    if (model.isEmpty || !allowedModels.contains(model)) {
      throw GeminiBackendException(
        'Le modèle $model utilise WebSocket. Sélectionnez gemini-live-1 ou '
        'gemini-live-duplex-1 pour WebRTC.',
        code: 'INVALID_MODEL',
      );
    }
    final instruction = request.systemInstruction.trim();
    if (instruction.length > maxSystemInstructionLength) {
      throw GeminiBackendException(
        'Instruction système trop longue (max $maxSystemInstructionLength caractères).',
        code: 'INVALID_SYSTEM_INSTRUCTION',
      );
    }

    final uri = _baseUri.replace(
      path: '${_baseUri.path.replaceAll(RegExp(r'/+$'), '')}/interactions',
    );

    final body = <String, dynamic>{
      'model': model,
      // Live Interactions API requires store: false.
      'store': false,
      if (instruction.isNotEmpty) 'system_instruction': instruction,
    };

    // Official Interactions API v1beta uses `speech_config` as an array of
    // `{ language, voice }` objects inside `generation_config`.
    final voice = request.voice?.trim() ?? '';
    final language = request.languageCode?.trim() ?? '';
    if (voice.isNotEmpty || language.isNotEmpty) {
      body['generation_config'] = {
        'speech_config': [
          {
            if (language.isNotEmpty) 'language': language,
            if (voice.isNotEmpty) 'voice': voice,
          },
        ],
      };
    }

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
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on Exception catch (e) {
      throw GeminiBackendException(
        'Erreur réseau lors de la création de l’interaction (${e.runtimeType}).',
        code: 'NETWORK_ERROR',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GeminiBackendException(
        _extractSafeError(
          response.body,
          fallback:
              'Échec de création d’interaction (HTTP ${response.statusCode}).',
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
        'Réponse invalide lors de la création de l’interaction.',
        statusCode: response.statusCode,
        code: 'INVALID_RESPONSE',
      );
    }

    final id =
        (decoded['id'] as String?)?.trim() ??
        _extractIdFromName(decoded['name'] as String?);
    if (id == null || id.isEmpty) {
      throw GeminiBackendException(
        'Identifiant d’interaction absent dans la réponse serveur.',
        statusCode: response.statusCode,
        code: 'MISSING_INTERACTION_ID',
      );
    }

    return GeminiInteractionInfo(
      id: id,
      model: (decoded['model'] as String?)?.trim().isNotEmpty == true
          ? (decoded['model'] as String).trim()
          : model,
      createdAt: DateTime.now().toUtc(),
    );
  }

  String? _extractIdFromName(String? name) {
    if (name == null || name.isEmpty) return null;
    final parts = name.split('/');
    return parts.isEmpty ? null : parts.last.trim();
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

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }
}
