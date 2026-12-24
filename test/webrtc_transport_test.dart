import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:jumia/models/transcript_entry.dart';
import 'package:jumia/services/live_session_manager.dart';
import 'package:jumia/services/network_profile.dart';
import 'package:jumia/services/reconnect_policy.dart';
import 'package:jumia/services/user_settings.dart';
import 'package:jumia/services/webrtc/gemini_connection_state.dart';
import 'package:jumia/services/webrtc/gemini_diagnostics.dart';
import 'package:jumia/services/webrtc/gemini_webrtc_engine.dart';
import 'package:jumia/services/webrtc/gemini_webrtc_transport.dart';
import 'package:jumia/services/webrtc/local_gemini_backend.dart';

import 'fakes/fake_live_audio_service.dart';
import 'fakes/in_memory_secure_store.dart';

class _FakeWebRtcEngine implements GeminiWebRtcEngine {
  _FakeWebRtcEngine({this.failOffer = false, this.autoConnect = true});

  final bool failOffer;
  final bool autoConnect;

  GeminiWebRtcEngineCallbacks? callbacks;
  String? appliedAnswer;
  final List<String> sentEvents = [];
  bool micEnabled = true;
  bool speakerphoneOn = true;
  bool? lastPreferSpeaker;
  OpusTuningConfig? lastOpusConfig;
  final List<int> appliedMaxBitrates = [];
  bool closed = false;

  @override
  Future<String> prepareOffer({
    required List<Map<String, dynamic>> iceServers,
    required GeminiWebRtcEngineCallbacks callbacks,
    Duration iceGatheringTimeout = const Duration(seconds: 4),
    bool preferSpeaker = true,
    OpusTuningConfig? opusConfig,
  }) async {
    this.callbacks = callbacks;
    lastPreferSpeaker = preferSpeaker;
    lastOpusConfig = opusConfig;
    speakerphoneOn = preferSpeaker;
    if (failOffer) {
      callbacks.onMicTrackPhase(MediaTrackPhase.error);
      throw StateError('mic denied');
    }
    callbacks.onMicTrackPhase(MediaTrackPhase.active);
    callbacks.onDataChannelPhase(DataChannelPhase.connecting);
    return 'v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\ns=-\r\n';
  }

  @override
  Future<void> applyAnswer(String sdpAnswer) async {
    appliedAnswer = sdpAnswer;
    if (autoConnect) {
      callbacks?.onIcePhase(IcePhase.connected);
      callbacks?.onDataChannelPhase(DataChannelPhase.open);
      callbacks?.onConnectionPhase(WebRtcConnectionPhase.connected);
    }
  }

  @override
  Future<void> sendEvent(String jsonPayload) async {
    sentEvents.add(jsonPayload);
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    micEnabled = enabled;
  }

  @override
  Future<bool> setMaxAudioBitrate(int maxBitrateBps) async {
    appliedMaxBitrates.add(maxBitrateBps);
    return true;
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    speakerphoneOn = enabled;
  }

  @override
  Future<WebRtcMediaStats?> getMediaStats() async {
    return const WebRtcMediaStats(
      bytesSent: 5500,
      bytesReceived: 6500,
      packetsSent: 120,
      packetsReceived: 130,
      packetsLost: 0,
      retransmittedPacketsSent: 0,
      jitterMs: 8.4,
      roundTripTimeMs: 42.0,
      codecMimeType: 'audio/opus',
      codecClockRate: 48000,
      codecChannels: 2,
      codecSdpFmtpLine: 'minptime=10;useinbandfec=1;usedtx=1;stereo=0',
      targetBitrateBps: 24000,
    );
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

Future<HttpServer> _startMockGeminiServer({
  required List<String> seenPaths,
  void Function(String contentType)? onSdpContentType,
  void Function(String? apiKeyHeader, bool hasQueryAuthToken)? onSdpAuth,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    seenPaths.add('${req.method} ${req.uri.path}');
    if (req.method == 'POST' && req.uri.path == '/v1beta/interactions') {
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode({'id': 'live-001', 'model': 'gemini-live-1'}),
      );
    } else if (req.method == 'POST' &&
        req.uri.path == '/v1beta/interactions/live-001/auth_tokens') {
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode({
          'auth_token': 'auth_tokens/ephemeral-test-token',
          'expire_time': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 15))
              .toIso8601String(),
        }),
      );
    } else if (req.method == 'POST' &&
        req.uri.path == '/v1beta/interactions/live-001:webrtc') {
      onSdpContentType?.call(req.headers.contentType?.mimeType ?? '');
      onSdpAuth?.call(
        req.headers.value('x-goog-api-key'),
        req.uri.queryParameters.containsKey('auth_token'),
      );
      final rawBody = await utf8.decoder.bind(req).join();
      final decoded = jsonDecode(rawBody) as Map<String, dynamic>;
      if (decoded['offer_sdp'] is! String) {
        req.response.statusCode = 400;
      } else {
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'answer_sdp': 'v=0\r\no=- 2 2 IN IP4 127.0.0.1\r\ns=-\r\n',
          }),
        );
      }
    } else if (req.method == 'DELETE' &&
        req.uri.path.startsWith('/v1beta/interactions/live-001/auth_tokens/')) {
      req.response.statusCode = 204;
    } else {
      req.response.statusCode = 404;
    }
    await req.response.close();
  });
  return server;
}

void main() {
  group('GeminiWebRTCTransport integration (loopback HTTP + fake engine)', () {
    test(
      'completes handshake, receives transcripts, records TTFA, revokes token',
      () async {
        final seen = <String>[];
        String? sdpMime;
        String? sdpKeyHeader;
        bool? hasQueryToken;
        final server = await _startMockGeminiServer(
          seenPaths: seen,
          onSdpContentType: (ct) => sdpMime = ct,
          onSdpAuth: (header, hasQuery) {
            sdpKeyHeader = header;
            hasQueryToken = hasQuery;
          },
        );
        addTearDown(server.close);

        final diagnostics = GeminiDiagnostics();
        final backend = LocalGeminiBackend(
          apiKeyProvider: () => 'dev-key',
          diagnostics: diagnostics,
          baseUri: Uri.parse('http://127.0.0.1:${server.port}/v1beta'),
          webrtcBaseUrl: 'http://127.0.0.1:${server.port}/v1beta/interactions',
        );
        late _FakeWebRtcEngine engine;
        final transport = GeminiWebRTCTransport(
          backend: backend,
          diagnostics: diagnostics,
          engineFactory: () => engine = _FakeWebRtcEngine(),
          reconnectPolicy: JitteredReconnectPolicy(
            maxAttempts: 2,
            jitterRatio: 0,
          ),
        );

        final err = await transport.connect(
          const GeminiSessionRequest(
            model: 'gemini-live-1',
            systemInstruction: 'Sois concis.',
          ),
        );
        expect(err, isNull);
        expect(transport.isConnected, isTrue);
        expect(sdpMime, 'application/json');
        expect(sdpKeyHeader, 'auth_tokens/ephemeral-test-token');
        expect(hasQueryToken, isFalse);
        expect(engine.appliedAnswer, contains('v=0'));
        expect(diagnostics.snapshot.icePhase, IcePhase.connected);
        expect(diagnostics.snapshot.dataChannelPhase, DataChannelPhase.open);
        expect(diagnostics.snapshot.micTrackPhase, MediaTrackPhase.active);
        expect(
          diagnostics.snapshot.webrtcPhase,
          WebRtcConnectionPhase.connected,
        );

        // Simulate official Live Interactions DataChannel transcript events &
        // remote audio arrival.
        engine.callbacks!.onFirstRemoteAudio();
        engine.callbacks!.onDataChannelMessage(
          jsonEncode({
            'event_type': 'output.transcript.start',
            'transcript_id': 'tr-1',
            'source': 'model',
          }),
        );
        engine.callbacks!.onDataChannelMessage(
          jsonEncode({
            'event_type': 'output.transcript.delta',
            'transcript_id': 'tr-1',
            'source': 'model',
            'transcription_type': 'interim',
            'text': 'ignored-interim',
          }),
        );
        engine.callbacks!.onDataChannelMessage(
          jsonEncode({
            'event_type': 'output.transcript.delta',
            'transcript_id': 'tr-1',
            'source': 'model',
            'transcription_type': 'final',
            'text': 'Bon',
          }),
        );
        engine.callbacks!.onDataChannelMessage(
          jsonEncode({
            'event_type': 'output.transcript.delta',
            'transcript_id': 'tr-1',
            'source': 'model',
            'transcription_type': 'final',
            'text': 'jour',
          }),
        );
        engine.callbacks!.onDataChannelMessage(
          jsonEncode({
            'event_type': 'output.transcript.stop',
            'transcript_id': 'tr-1',
            'source': 'model',
          }),
        );
        expect(diagnostics.snapshot.timeToFirstAudioMs, isNotNull);
        expect(transport.transcripts.single.text, 'Bonjour');
        expect(transport.transcripts.single.role, 'model');

        // Send discrete text turn on gemini-live-1.
        final sent = await transport.sendText('Salut');
        expect(sent, isTrue);
        expect(engine.sentEvents.length, 1);

        await transport.disconnect();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(engine.closed, isTrue);
        expect(transport.isConnected, isFalse);
        expect(seen, contains('POST /v1beta/interactions'));
        expect(
          seen,
          contains('POST /v1beta/interactions/live-001/auth_tokens'),
        );
        expect(seen, contains('POST /v1beta/interactions/live-001:webrtc'));
        expect(
          seen.any(
            (s) => s.startsWith(
              'DELETE /v1beta/interactions/live-001/auth_tokens/',
            ),
          ),
          isTrue,
        );

        transport.dispose();
        await backend.dispose();
        diagnostics.dispose();
      },
    );

    test('rejects mid-session text turns on gemini-live-duplex-1', () async {
      final server = await _startMockGeminiServer(seenPaths: []);
      addTearDown(server.close);
      final diagnostics = GeminiDiagnostics();
      final backend = LocalGeminiBackend(
        apiKeyProvider: () => 'dev-key',
        diagnostics: diagnostics,
        baseUri: Uri.parse('http://127.0.0.1:${server.port}/v1beta'),
        webrtcBaseUrl: 'http://127.0.0.1:${server.port}/v1beta/interactions',
      );
      final transport = GeminiWebRTCTransport(
        backend: backend,
        diagnostics: diagnostics,
        engineFactory: _FakeWebRtcEngine.new,
      );

      final err = await transport.connect(
        const GeminiSessionRequest(
          model: 'gemini-live-duplex-1',
          systemInstruction: 'Duplex',
        ),
      );
      expect(err, isNull);
      expect(await transport.sendText('Hello'), isFalse);
      expect(diagnostics.snapshot.lastError, contains('gemini-live-duplex-1'));

      await transport.disconnect();
      transport.dispose();
      await backend.dispose();
      diagnostics.dispose();
    });

    test(
      'supports sequential sessions cleanly without leaking engines',
      () async {
        final server = await _startMockGeminiServer(seenPaths: []);
        addTearDown(server.close);
        final diagnostics = GeminiDiagnostics();
        final backend = LocalGeminiBackend(
          apiKeyProvider: () => 'dev-key',
          diagnostics: diagnostics,
          baseUri: Uri.parse('http://127.0.0.1:${server.port}/v1beta'),
          webrtcBaseUrl: 'http://127.0.0.1:${server.port}/v1beta/interactions',
        );
        final engines = <_FakeWebRtcEngine>[];
        final transport = GeminiWebRTCTransport(
          backend: backend,
          diagnostics: diagnostics,
          engineFactory: () {
            final e = _FakeWebRtcEngine();
            engines.add(e);
            return e;
          },
        );

        for (var i = 0; i < 3; i++) {
          expect(
            await transport.connect(
              const GeminiSessionRequest(
                model: 'gemini-live-1',
                systemInstruction: 'Session test',
              ),
            ),
            isNull,
          );
          await transport.disconnect();
        }
        expect(engines.length, 3);
        expect(engines.every((e) => e.closed), isTrue);

        transport.dispose();
        await backend.dispose();
        diagnostics.dispose();
      },
    );
  });

  group('LiveSessionManager WebRTC integration', () {
    test(
      'surfaces real WebRTC error without falling back to WebSocket',
      () async {
        final settings = UserSettings(secureStore: InMemorySecureStore());
        await settings.load();
        await settings.setApiKey('dev-key');
        await settings.setTransportMode(LiveTransportMode.webrtc);
        await settings.setModel('gemini-live-1');

        final diagnostics = GeminiDiagnostics();
        final server = await _startMockGeminiServer(seenPaths: []);
        addTearDown(server.close);
        final backend = LocalGeminiBackend(
          apiKeyProvider: () => settings.effectiveApiKey,
          diagnostics: diagnostics,
          baseUri: Uri.parse('http://127.0.0.1:${server.port}/v1beta'),
          webrtcBaseUrl: 'http://127.0.0.1:${server.port}/v1beta/interactions',
        );
        final transport = GeminiWebRTCTransport(
          backend: backend,
          diagnostics: diagnostics,
          engineFactory: () => _FakeWebRtcEngine(failOffer: true),
        );
        final audio = FakeLiveAudioService();
        final manager = LiveSessionManager(
          settings: settings,
          audio: audio,
          backendClient: backend,
          webrtcTransport: transport,
          diagnostics: diagnostics,
        );

        final err = await manager.start();
        expect(err, isNotNull);
        expect(manager.uiState, LiveSessionUiState.error);
        expect(manager.activeTransportLabel, contains('WebRTC'));
        expect(manager.controllerForTest, isNull);

        manager.dispose();
        transport.dispose();
        await backend.dispose();
      },
    );

    test('refuses WebRTC start when model is WebSocket-only and clears error when compatible model is chosen', () async {
      final settings = UserSettings(secureStore: InMemorySecureStore());
      await settings.load();
      await settings.setApiKey('dev-key');
      await settings.setTransportMode(LiveTransportMode.webrtc);
      // Default model is gemini-4-live (WebSocket-only).

      final audio = FakeLiveAudioService();
      final manager = LiveSessionManager(settings: settings, audio: audio);

      final err = await manager.start();
      expect(err, contains('WebSocket'));
      expect(manager.uiState, LiveSessionUiState.error);
      expect(manager.diagnosticsSnapshot.lastError, isNotNull);

      await settings.setModel('gemini-live-1');
      expect(manager.uiState, LiveSessionUiState.disconnected);
      expect(manager.errorMessage, isNull);
      expect(manager.diagnosticsSnapshot.lastError, isNull);
      manager.dispose();
    });

    test('refuses WebRTC start when microphone permission is denied', () async {
      final settings = UserSettings(secureStore: InMemorySecureStore());
      await settings.load();
      await settings.setApiKey('dev-key');
      await settings.setModel('gemini-live-1');
      await settings.setTransportMode(LiveTransportMode.webrtc);

      final audio = FakeLiveAudioService()..permissionGranted = false;
      final manager = LiveSessionManager(settings: settings, audio: audio);

      final err = await manager.start();
      expect(err, contains('Permission micro refusée'));
      expect(manager.uiState, LiveSessionUiState.error);
      expect(manager.diagnosticsSnapshot.micTrackPhase, MediaTrackPhase.error);
      manager.dispose();
    });

    test(
      'releases WebRTC engine cleanly on interaction.completed event',
      () async {
        final server = await _startMockGeminiServer(seenPaths: []);
        addTearDown(server.close);
        final diagnostics = GeminiDiagnostics();
        final backend = LocalGeminiBackend(
          apiKeyProvider: () => 'dev-key',
          diagnostics: diagnostics,
          baseUri: Uri.parse('http://127.0.0.1:${server.port}/v1beta'),
          webrtcBaseUrl: 'http://127.0.0.1:${server.port}/v1beta/interactions',
        );
        late _FakeWebRtcEngine engine;
        final transport = GeminiWebRTCTransport(
          backend: backend,
          diagnostics: diagnostics,
          engineFactory: () => engine = _FakeWebRtcEngine(),
        );

        expect(
          await transport.connect(
            const GeminiSessionRequest(
              model: 'gemini-live-1',
              systemInstruction: 'Complete test',
            ),
          ),
          isNull,
        );
        engine.callbacks!.onDataChannelMessage(
          jsonEncode({'event_type': 'interaction.completed'}),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(engine.closed, isTrue);
        expect(transport.isConnected, isFalse);
        expect(
          diagnostics.snapshot.interactionStatus,
          InteractionStatus.completed,
        );

        transport.dispose();
        await backend.dispose();
        diagnostics.dispose();
      },
    );

    test(
      'rejects mid-session text synchronously on gemini-live-duplex-1',
      () async {
        final settings = UserSettings(secureStore: InMemorySecureStore());
        await settings.load();
        await settings.setApiKey('dev-key');
        await settings.setTransportMode(LiveTransportMode.webrtc);
        await settings.setModel('gemini-live-duplex-1');

        final server = await _startMockGeminiServer(seenPaths: []);
        addTearDown(server.close);
        final diagnostics = GeminiDiagnostics();
        final backend = LocalGeminiBackend(
          apiKeyProvider: () => settings.effectiveApiKey,
          diagnostics: diagnostics,
          baseUri: Uri.parse('http://127.0.0.1:${server.port}/v1beta'),
          webrtcBaseUrl: 'http://127.0.0.1:${server.port}/v1beta/interactions',
        );
        final transport = GeminiWebRTCTransport(
          backend: backend,
          diagnostics: diagnostics,
          engineFactory: () => _FakeWebRtcEngine(),
        );
        final manager = LiveSessionManager(
          settings: settings,
          audio: FakeLiveAudioService(),
          backendClient: backend,
          webrtcTransport: transport,
          diagnostics: diagnostics,
        );

        expect(await manager.start(), isNull);
        expect(manager.sendText('Bonjour'), isFalse);
        expect(manager.errorMessage, contains('gemini-live-duplex-1'));

        await manager.stop();
        manager.dispose();
        transport.dispose();
        await backend.dispose();
      },
    );
  });
}
