import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jumia/models/conversation_record.dart';
import 'package:jumia/models/transcript_entry.dart';
import 'package:jumia/services/conversation_history_store.dart';
import 'package:jumia/services/live_session_manager.dart';
import 'package:jumia/services/network_profile.dart';
import 'package:jumia/services/user_settings.dart';
import 'package:jumia/services/webrtc/gemini_connection_state.dart';
import 'package:jumia/services/webrtc/gemini_diagnostics.dart';
import 'package:jumia/services/webrtc/gemini_webrtc_engine.dart';
import 'package:jumia/services/webrtc/gemini_webrtc_transport.dart';
import 'package:jumia/services/webrtc/local_gemini_backend.dart';

import 'fakes/fake_live_audio_service.dart';
import 'fakes/in_memory_secure_store.dart';

class _StubWebRtcEngine implements GeminiWebRtcEngine {
  GeminiWebRtcEngineCallbacks? callbacks;

  @override
  Future<String> prepareOffer({
    required List<Map<String, dynamic>> iceServers,
    required GeminiWebRtcEngineCallbacks callbacks,
    Duration iceGatheringTimeout = const Duration(seconds: 4),
    bool preferSpeaker = true,
    OpusTuningConfig? opusConfig,
  }) async {
    this.callbacks = callbacks;
    return 'v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\ns=-\r\n';
  }

  @override
  Future<void> applyAnswer(String sdpAnswer) async {
    callbacks?.onIcePhase(IcePhase.connected);
    callbacks?.onDataChannelPhase(DataChannelPhase.open);
    callbacks?.onConnectionPhase(WebRtcConnectionPhase.connected);
  }

  @override
  Future<void> sendEvent(String jsonPayload) async {}

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {}

  @override
  Future<bool> setMaxAudioBitrate(int maxBitrateBps) async => false;

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {}

  @override
  Future<WebRtcMediaStats?> getMediaStats() async => null;

  @override
  Future<void> close() async {}
}

Future<HttpServer> _startSimpleGeminiServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    if (req.uri.path == '/v1beta/interactions') {
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode({'id': 'conv-1', 'model': 'gemini-live-1'}),
      );
    } else if (req.uri.path == '/v1beta/interactions/conv-1/auth_tokens') {
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode({
          'auth_token': 'auth_tokens/ephemeral-test',
          'expire_time': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 10))
              .toIso8601String(),
        }),
      );
    } else if (req.uri.path == '/v1beta/interactions/conv-1:webrtc') {
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode({
          'answer_sdp': 'v=0\r\no=- 2 2 IN IP4 127.0.0.1\r\ns=-\r\n',
        }),
      );
    } else {
      req.response.statusCode = 204;
    }
    await req.response.close();
  });
  return server;
}

void main() {
  group('ConversationHistoryStore', () {
    test('persists, reloads, deletes and clears records cleanly', () async {
      final store = InMemorySecureStore();
      final history = ConversationHistoryStore(secureStore: store);
      await history.load();
      expect(history.isEmpty, isTrue);

      final first = ConversationRecord(
        id: 'conv-a',
        title: ConversationRecord.deriveTitle([
          ConversationMessage(
            role: 'user',
            text: 'Explique-moi la photosynthèse simplement',
            timestamp: DateTime(2026, 12, 23, 10, 0),
          ),
        ]),
        createdAt: DateTime(2026, 12, 23, 10, 0),
        updatedAt: DateTime(2026, 12, 23, 10, 1),
        model: 'gemini-live-1',
        transport: 'webrtc',
        messages: [
          ConversationMessage(
            role: 'user',
            text: 'Explique-moi la photosynthèse simplement',
            timestamp: DateTime(2026, 12, 23, 10, 0),
          ),
          ConversationMessage(
            role: 'model',
            text: 'Les plantes transforment la lumière en énergie.',
            timestamp: DateTime(2026, 12, 23, 10, 1),
          ),
        ],
      );

      await history.saveRecord(first);
      expect(history.records.length, 1);
      expect(history.records.first.title, startsWith('Explique-moi'));

      final reloaded = ConversationHistoryStore(secureStore: store);
      await reloaded.load();
      expect(reloaded.records.length, 1);
      expect(reloaded.records.first.id, 'conv-a');
      expect(reloaded.records.first.messages.length, 2);

      await reloaded.deleteRecord('conv-a');
      expect(reloaded.isEmpty, isTrue);

      await reloaded.saveRecord(first);
      await reloaded.clearAll();
      expect(reloaded.isEmpty, isTrue);
    });
  });

  group('LiveSessionManager new chat and history archiving', () {
    test('startNewChat archives transcripts and resets session', () async {
      final server = await _startSimpleGeminiServer();
      addTearDown(server.close);

      final secureStore = InMemorySecureStore();
      final settings = UserSettings(secureStore: secureStore);
      await settings.load();
      await settings.setApiKey('dev-key');
      await settings.setModel('gemini-live-1');
      await settings.setTransportMode(LiveTransportMode.webrtc);

      final history = ConversationHistoryStore(secureStore: secureStore);
      await history.load();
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
        engineFactory: _StubWebRtcEngine.new,
      );
      final manager = LiveSessionManager(
        settings: settings,
        audio: FakeLiveAudioService(),
        backendClient: backend,
        webrtcTransport: transport,
        diagnostics: diagnostics,
        historyStore: history,
      );

      expect(await manager.start(), isNull);
      expect(await transport.sendText('Bonjour Gemini'), isTrue);
      expect(manager.transcripts.length, 1);

      final archived = await manager.startNewChat();
      expect(archived, isTrue);
      expect(manager.isConnected, isFalse);
      expect(manager.transcripts, isEmpty);
      expect(manager.uiState, LiveSessionUiState.disconnected);
      expect(history.records.length, 1);
      expect(history.records.first.messages.single.text, 'Bonjour Gemini');

      manager.dispose();
      transport.dispose();
      await backend.dispose();
    });
  });
}
