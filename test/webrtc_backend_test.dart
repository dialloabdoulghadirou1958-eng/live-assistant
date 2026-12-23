import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:jumia/services/webrtc/gemini_connection_state.dart';
import 'package:jumia/services/webrtc/gemini_diagnostics.dart';
import 'package:jumia/services/webrtc/gemini_interaction_service.dart';
import 'package:jumia/services/webrtc/local_gemini_backend.dart';
import 'package:jumia/services/webrtc/remote_gemini_backend.dart';

void main() {
  group('sanitizeSensitiveMessage', () {
    test('redacts API keys, auth_tokens, query params, and header values', () {
      const raw =
          'fail key=AIzaSyAbCdEfGhIjKlMnOpQrStUvWxYz '
          'https://example.com?auth_token=secret123&key=AIza123456789012345 '
          'auth_tokens/abcdef0123456789 Bearer my-jwt-token '
          'x-goog-api-key: header-secret-val';
      final cleaned = sanitizeSensitiveMessage(raw);
      expect(cleaned, isNot(contains('AIzaSyAbCdEfGhIjKlMnOpQrStUvWxYz')));
      expect(cleaned, isNot(contains('secret123')));
      expect(cleaned, isNot(contains('abcdef0123456789')));
      expect(cleaned, isNot(contains('my-jwt-token')));
      expect(cleaned, isNot(contains('header-secret-val')));
      expect(cleaned, isNot(contains(r'$1')));
      expect(cleaned, contains('?auth_token=[REDACTED]'));
      expect(cleaned, contains('&key=[REDACTED]'));
      expect(cleaned, contains('auth_tokens/[REDACTED]'));
      expect(cleaned, contains('Bearer [REDACTED]'));
      expect(cleaned, contains('x-goog-api-key: [REDACTED]'));
      expect(cleaned, contains('[KEY]'));
    });

    test('GeminiEphemeralToken.toString redacts token value', () {
      final token = GeminiEphemeralToken(
        value: 'auth_tokens/0123456789abcdef',
        interactionId: 'int-1',
        expiresAt: DateTime.utc(2026, 12, 22, 12, 0),
      );
      expect(token.toString(), isNot(contains('0123456789abcdef')));
      expect(token.toString(), contains('[REDACTED]'));
      expect(token.tokenSegment, '0123456789abcdef');
    });
  });

  group('LocalGeminiBackend unit tests', () {
    test(
      'creates interaction with store: false, mints and revokes token',
      () async {
        final requests = <http.Request>[];
        final mockClient = MockClient((req) async {
          requests.add(req);
          if (req.method == 'POST' && req.url.path.endsWith('/interactions')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['store'], isFalse);
            expect(body['model'], 'gemini-live-1');
            final genConfig = body['generation_config'] as Map<String, dynamic>;
            final speechList = genConfig['speech_config'] as List<dynamic>;
            expect(speechList, hasLength(1));
            final speech = speechList.single as Map<String, dynamic>;
            expect(speech['language'], 'fr-FR');
            expect(speech['voice'], 'Puck');
            expect(speech, isNot(contains('language_code')));
            expect(speech, isNot(contains('voice_config')));
            expect(req.headers['x-goog-api-key'], 'dev-key');
            expect(req.url.queryParameters, isNot(contains('key')));
            return http.Response(
              jsonEncode({'id': 'inter-42', 'model': 'gemini-live-1'}),
              200,
            );
          }
          if (req.method == 'POST' &&
              req.url.path.endsWith('/interactions/inter-42/auth_tokens')) {
            return http.Response(
              jsonEncode({
                'name': 'interactions/inter-42/auth_tokens/tok-hex',
                'auth_token': 'auth_tokens/tok-hex',
                'expire_time': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 15))
                    .toIso8601String(),
              }),
              200,
            );
          }
          if (req.method == 'DELETE' &&
              req.url.path.endsWith(
                '/interactions/inter-42/auth_tokens/tok-hex',
              )) {
            return http.Response('', 204);
          }
          return http.Response('unexpected', 404);
        });

        final diagnostics = GeminiDiagnostics();
        final backend = LocalGeminiBackend(
          apiKeyProvider: () => 'dev-key',
          diagnostics: diagnostics,
          httpClient: mockClient,
        );

        final bootstrap = await backend.createSession(
          const GeminiSessionRequest(
            model: 'gemini-live-1',
            systemInstruction: 'Réponds brièvement.',
            voice: 'Puck',
            languageCode: 'fr-FR',
          ),
        );

        expect(bootstrap.interaction.id, 'inter-42');
        expect(bootstrap.token.value, 'auth_tokens/tok-hex');
        expect(diagnostics.snapshot.backendStatus, BackendStatus.ready);
        expect(
          diagnostics.snapshot.interactionStatus,
          InteractionStatus.active,
        );
        expect(diagnostics.snapshot.tokenStatus, TokenStatus.valid);
        expect(diagnostics.snapshot.backendStartMs, isNotNull);

        final revoked = await backend.revokeToken(bootstrap.token);
        expect(revoked, isTrue);
        expect(diagnostics.snapshot.tokenStatus, TokenStatus.revoked);
        expect(requests.length, 3);

        await backend.dispose();
        expect(backend.status, BackendStatus.stopped);
        diagnostics.dispose();
      },
    );

    test('rejects unsupported model and missing API key cleanly', () async {
      final diagnostics = GeminiDiagnostics();
      final noKey = LocalGeminiBackend(
        apiKeyProvider: () => null,
        diagnostics: diagnostics,
      );
      expect(
        () => noKey.createSession(
          const GeminiSessionRequest(
            model: 'gemini-live-1',
            systemInstruction: 'Test',
          ),
        ),
        throwsA(isA<GeminiBackendException>()),
      );

      final withKey = LocalGeminiBackend(
        apiKeyProvider: () => 'dev-key',
        diagnostics: diagnostics,
      );
      expect(
        () => withKey.createSession(
          const GeminiSessionRequest(
            model: 'unknown-model',
            systemInstruction: 'Test',
          ),
        ),
        throwsA(isA<GeminiBackendException>()),
      );
      expect(
        () => withKey.createSession(
          const GeminiSessionRequest(
            model: 'gemini-4-live',
            systemInstruction: 'Test',
          ),
        ),
        throwsA(
          isA<GeminiBackendException>().having(
            (e) => e.code,
            'code',
            'INVALID_MODEL',
          ),
        ),
      );

      await noKey.dispose();
      await withKey.dispose();
      diagnostics.dispose();
    });

    test('propagates HTTP error without leaking secrets', () async {
      final mockClient = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'message': 'Invalid key AIzaSySecretKey1234567890'},
          }),
          403,
        ),
      );
      final diagnostics = GeminiDiagnostics();
      final backend = LocalGeminiBackend(
        apiKeyProvider: () => 'AIzaSySecretKey1234567890',
        diagnostics: diagnostics,
        httpClient: mockClient,
      );

      await expectLater(
        backend.createSession(
          const GeminiSessionRequest(
            model: 'gemini-live-1',
            systemInstruction: 'Test',
          ),
        ),
        throwsA(
          isA<GeminiBackendException>().having(
            (e) => e.message,
            'sanitized message',
            isNot(contains('AIzaSySecretKey1234567890')),
          ),
        ),
      );
      expect(
        diagnostics.snapshot.lastError,
        isNot(contains('AIzaSySecretKey1234567890')),
      );

      await backend.dispose();
      diagnostics.dispose();
    });
  });

  group('RemoteGeminiBackend', () {
    test('rejects insecure non-loopback HTTP endpoint', () async {
      final backend = RemoteGeminiBackend(
        baseUri: Uri.parse('http://example.com/api/live'),
      );
      await expectLater(
        backend.start(),
        throwsA(isA<GeminiBackendException>()),
      );
      await backend.dispose();
    });

    test(
      'completes session lifecycle against real loopback HttpServer',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        server.listen((req) async {
          req.response.headers.contentType = ContentType.json;
          if (req.method == 'POST' && req.uri.path == '/api/live/session') {
            req.response.write(
              jsonEncode({
                'interaction_id': 'srv-99',
                'model': 'gemini-live-1',
                'auth_token': 'auth_tokens/remote-token',
                'expire_time': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 10))
                    .toIso8601String(),
              }),
            );
          } else if (req.method == 'DELETE' &&
              req.uri.path == '/api/live/token') {
            req.response.statusCode = 204;
          } else {
            req.response.statusCode = 404;
          }
          await req.response.close();
        });

        final backend = RemoteGeminiBackend(
          baseUri: Uri.parse('http://127.0.0.1:${server.port}/api/live'),
        );
        final bootstrap = await backend.createSession(
          const GeminiSessionRequest(
            model: 'gemini-live-1',
            systemInstruction: 'Bonjour',
          ),
        );
        expect(bootstrap.interaction.id, 'srv-99');
        expect(bootstrap.token.value, 'auth_tokens/remote-token');
        expect(await backend.revokeToken(bootstrap.token), isTrue);
        await backend.dispose();
      },
    );
  });
}
