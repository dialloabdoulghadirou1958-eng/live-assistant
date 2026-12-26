import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:jumia/models/transcript_entry.dart';
import 'package:jumia/services/live_session_manager.dart';
import 'package:jumia/services/livekit/livekit_model_catalog.dart';
import 'package:jumia/services/livekit/livekit_room_engine.dart';
import 'package:jumia/services/livekit/livekit_transport.dart';
import 'package:jumia/services/network_profile.dart';
import 'package:jumia/services/user_settings.dart';
import 'package:jumia/services/webrtc/gemini_connection_state.dart';
import 'package:jumia/services/webrtc/gemini_diagnostics.dart';

import 'fakes/fake_live_audio_service.dart';
import 'fakes/in_memory_secure_store.dart';

class _FakeLiveKitRoomEngine implements LiveKitRoomEngine {
  final _events = StreamController<LiveKitEngineEvent>.broadcast();

  LiveKitSessionConnectRequest? lastRequest;
  LiveKitTokenResult? lastToken;
  final List<String> sentTexts = <String>[];
  bool connected = false;
  bool micEnabled = true;
  bool speakerphoneOn = true;
  int disconnectCalls = 0;
  bool disposed = false;
  LiveKitRtpStatsSnapshot? nextRtpStats;

  @override
  Stream<LiveKitEngineEvent> get events => _events.stream;

  void emit(LiveKitEngineEvent event) {
    if (!_events.isClosed) {
      _events.add(event);
    }
  }

  @override
  Future<LiveKitTokenResult> fetchToken(
    LiveKitSessionConnectRequest request,
  ) async {
    lastRequest = request;
    return const LiveKitTokenResult(
      serverUrl: 'wss://live-assistant-lb3kx7yo.livekit.cloud',
      participantToken: 'header.payload.signature',
      roomName: 'live-assistant-test',
      participantName: 'Utilisateur',
    );
  }

  @override
  Future<void> connect({
    required LiveKitTokenResult token,
    required LiveKitSessionConnectRequest request,
  }) async {
    lastToken = token;
    lastRequest = request;
    connected = true;
    micEnabled = request.enableMicrophone;
    emit(const LiveKitRoomConnected());
    if (request.enableMicrophone) {
      emit(const LiveKitMicPublished());
    }
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    micEnabled = enabled;
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    speakerphoneOn = enabled;
  }

  @override
  Future<void> sendText(String text) async {
    sentTexts.add(text);
  }

  @override
  Future<LiveKitRtpStatsSnapshot?> collectRtpStats() async => nextRtpStats;

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    connected = false;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _events.close();
  }
}

class _SlowStatsLiveKitRoomEngine extends _FakeLiveKitRoomEngine {
  _SlowStatsLiveKitRoomEngine(this._statsGate);

  final Completer<LiveKitRtpStatsSnapshot?> _statsGate;
  int statsCalls = 0;

  @override
  Future<LiveKitRtpStatsSnapshot?> collectRtpStats() {
    statsCalls++;
    return _statsGate.future;
  }
}

void main() {
  group('LiveKitModelCatalog', () {
    test('accepts exclusively gemini-4-live and gemini-3.8-live', () {
      expect(LiveKitModelCatalog.isAllowed('gemini-4-live'), isTrue);
      expect(LiveKitModelCatalog.isAllowed(' gemini-3.8-live '), isTrue);
      expect(
        LiveKitModelCatalog.validateOrThrow('gemini-4-live'),
        'gemini-4-live',
      );
      expect(
        LiveKitModelCatalog.validateOrThrow('gemini-3.8-live'),
        'gemini-3.8-live',
      );

      for (final bad in <String>[
        '',
        'google/gemini-4-live',
        'gemini-live-1',
        'gemini-live-duplex-1',
        'gemini-3.8-live-extended-thinking',
      ]) {
        expect(LiveKitModelCatalog.isAllowed(bad), isFalse);
        expect(
          () => LiveKitModelCatalog.validateOrThrow(bad),
          throwsArgumentError,
        );
      }
    });
  });

  group('LiveKitTransport', () {
    late _FakeLiveKitRoomEngine engine;
    late GeminiDiagnostics diagnostics;
    late List<String> fatalErrors;
    late int interruptionCount;
    late LiveKitTransport transport;

    setUp(() {
      engine = _FakeLiveKitRoomEngine();
      diagnostics = GeminiDiagnostics();
      fatalErrors = <String>[];
      interruptionCount = 0;
      transport = LiveKitTransport(
        engine: engine,
        diagnostics: diagnostics,
        onFatalError: fatalErrors.add,
        onInterruption: () => interruptionCount++,
      );
    });

    tearDown(() async {
      transport.dispose();
      diagnostics.dispose();
    });

    test('connects, updates transcripts, handles barge-in and sendText', () async {
      final err = await transport.connect(
        model: 'gemini-4-live',
        voice: 'Puck',
        language: 'fr-FR',
        systemInstruction: 'Sois clair.',
        agentName: LiveKitModelCatalog.defaultAgentName,
        tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
        tokenEndpointUrl: '',
        devTokenServerId: 'test-dev-token-server-id',
        dataProfile: NetworkDataProfile.balanced,
        speakerphoneEnabled: true,
        useVoiceProcessing: true,
      );

      expect(err, isNull);
      expect(transport.isConnected, isTrue);
      expect(engine.lastRequest?.model, 'gemini-4-live');
      expect(
        engine.lastRequest?.tokenSourceMode,
        LiveKitTokenSourceMode.developmentServer,
      );
      expect(engine.lastRequest?.tokenEndpointUrl, isEmpty);
      expect(engine.lastRequest?.agentDeployment, isNull);
      expect(
        engine.lastRequest?.agentName,
        LiveKitModelCatalog.defaultAgentName,
      );
      expect(engine.lastRequest?.toAgentMetadataJson(), <String, dynamic>{
        'model': 'gemini-4-live',
        'voice': 'Puck',
        'language': 'fr-FR',
        'instructions': 'Sois clair.',
      });

      engine.emit(const LiveKitRemoteAudioSubscribed());
      engine.emit(const LiveKitAgentStateChanged(LiveKitAgentState.speaking));
      await Future<void>.delayed(Duration.zero);
      expect(transport.agentState, LiveKitAgentState.speaking);
      expect(transport.isModelSpeaking, isTrue);

      engine.emit(const LiveKitAgentStateChanged(LiveKitAgentState.listening));
      await Future<void>.delayed(Duration.zero);
      // Normal end-of-turn (agent stops speaking while user is silent) must
      // NOT emit a false barge-in interruption pulse.
      expect(interruptionCount, 0);

      // Genuine barge-in: user starts speaking while agent is speaking.
      engine.emit(const LiveKitAgentStateChanged(LiveKitAgentState.speaking));
      engine.emit(const LiveKitSpeakingUpdated(isUser: true, speaking: true));
      await Future<void>.delayed(Duration.zero);
      expect(interruptionCount, 1);

      engine.emit(
        const LiveKitTranscriptChunk(
          segmentId: 'u1',
          isUser: true,
          text: 'Bon',
          isFinal: false,
          isIncrementalAppend: false,
        ),
      );
      engine.emit(
        const LiveKitTranscriptChunk(
          segmentId: 'u1',
          isUser: true,
          text: 'Bonjour',
          isFinal: true,
          isIncrementalAppend: false,
        ),
      );
      engine.emit(
        const LiveKitTranscriptChunk(
          segmentId: 'a1',
          isUser: false,
          text: 'Salut ',
          isFinal: false,
          isIncrementalAppend: true,
        ),
      );
      engine.emit(
        const LiveKitTranscriptChunk(
          segmentId: 'a1',
          isUser: false,
          text: 'comment ça va ?',
          isFinal: true,
          isIncrementalAppend: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(transport.transcripts.length, 2);
      expect(transport.transcripts[0].role, 'user');
      expect(transport.transcripts[0].text, 'Bonjour');
      expect(transport.transcripts[1].role, 'model');
      expect(transport.transcripts[1].text, 'Salut comment ça va ?');

      final sent = await transport.sendText('Question texte');
      expect(sent, isTrue);
      expect(engine.sentTexts, <String>['Question texte']);
      expect(transport.transcripts.last.text, 'Question texte');
    });

    test('rejects missing Development Token Server ID', () async {
      final err = await transport.connect(
        model: 'gemini-4-live',
        voice: 'Puck',
        language: 'fr-FR',
        systemInstruction: 'Test',
        agentName: LiveKitModelCatalog.defaultAgentName,
        tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
        tokenEndpointUrl: '',
        devTokenServerId: '   ',
        dataProfile: NetworkDataProfile.balanced,
        speakerphoneEnabled: true,
        useVoiceProcessing: true,
      );

      expect(err, contains('Development Token Server'));
      expect(transport.isConnected, isFalse);
      expect(engine.lastRequest, isNull);
    });

    test('generates unique roomName and participantIdentity per session', () async {
      await transport.connect(
        model: 'gemini-4-live',
        voice: 'Puck',
        language: 'fr-FR',
        systemInstruction: 'Test',
        agentName: LiveKitModelCatalog.defaultAgentName,
        tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
        tokenEndpointUrl: '',
        devTokenServerId: 'test-dev-token-server-id',
        dataProfile: NetworkDataProfile.balanced,
        speakerphoneEnabled: true,
        useVoiceProcessing: true,
      );
      final firstRoom = engine.lastRequest?.roomName;
      final firstIdentity = engine.lastRequest?.participantIdentity;

      await transport.connect(
        model: 'gemini-3.8-live',
        voice: 'Puck',
        language: 'fr-FR',
        systemInstruction: 'Test 2',
        agentName: LiveKitModelCatalog.defaultAgentName,
        tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
        tokenEndpointUrl: '',
        devTokenServerId: 'test-dev-token-server-id',
        dataProfile: NetworkDataProfile.balanced,
        speakerphoneEnabled: true,
        useVoiceProcessing: true,
      );
      final secondRoom = engine.lastRequest?.roomName;
      final secondIdentity = engine.lastRequest?.participantIdentity;

      expect(firstRoom, isNotNull);
      expect(secondRoom, isNotNull);
      expect(firstRoom, isNot(equals(secondRoom)));
      expect(firstIdentity, isNot(equals(secondIdentity)));
      expect(engine.lastRequest?.model, 'gemini-3.8-live');
      expect(engine.lastRequest?.toAgentMetadataJson()['model'], 'gemini-3.8-live');
    });

    test('triggers fatal error when agent fails to join before timeout', () async {
      final err = await transport.connect(
        model: 'gemini-3.8-live',
        voice: 'Puck',
        language: 'fr-FR',
        systemInstruction: 'Test',
        agentName: LiveKitModelCatalog.defaultAgentName,
        tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
        tokenEndpointUrl: '',
        devTokenServerId: 'test-dev-token-server-id',
        dataProfile: NetworkDataProfile.balanced,
        speakerphoneEnabled: true,
        useVoiceProcessing: true,
        agentTimeout: const Duration(milliseconds: 30),
      );

      expect(err, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(fatalErrors, isNotEmpty);
      expect(fatalErrors.single, contains('Aucun agent LiveKit actif'));
      expect(transport.isConnected, isFalse);
    });

    test('surfaces sanitized lk.agent.error and disconnects', () async {
      await transport.connect(
        model: 'gemini-4-live',
        voice: 'Puck',
        language: 'fr-FR',
        systemInstruction: 'Test',
        agentName: LiveKitModelCatalog.defaultAgentName,
        tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
        tokenEndpointUrl: '',
        devTokenServerId: 'test-dev-token-server-id',
        dataProfile: NetworkDataProfile.balanced,
        speakerphoneEnabled: true,
        useVoiceProcessing: true,
      );

      engine.emit(
        const LiveKitAgentErrorReceived(
          code: 'CONFIG_ERROR',
          message: 'GOOGLE_API_KEY manquante',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(fatalErrors.single, 'GOOGLE_API_KEY manquante (CONFIG_ERROR)');
      expect(engine.disconnectCalls, greaterThanOrEqualTo(1));
    });

    test('prevents overlapping collectRtpStats calls while slow poll runs', () async {
      final gate = Completer<LiveKitRtpStatsSnapshot?>();
      final slowEngine = _SlowStatsLiveKitRoomEngine(gate);
      final slowTransport = LiveKitTransport(
        engine: slowEngine,
        diagnostics: diagnostics,
      );
      addTearDown(slowTransport.dispose);

      await slowTransport.connect(
        model: 'gemini-4-live',
        voice: 'Puck',
        language: 'fr-FR',
        systemInstruction: 'Test',
        agentName: LiveKitModelCatalog.defaultAgentName,
        tokenSourceMode: LiveKitTokenSourceMode.developmentServer,
        tokenEndpointUrl: '',
        devTokenServerId: 'test-dev-token-server-id',
        dataProfile: NetworkDataProfile.balanced,
        speakerphoneEnabled: true,
        useVoiceProcessing: true,
      );

      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(slowEngine.statsCalls, 1);
      gate.complete(null);
      await Future<void>.delayed(Duration.zero);
    });
  });

  group('LiveSessionManager with LiveKit', () {
    test(
      'starts LiveKit without opening record/SoLoud and routes sendText',
      () async {
        final store = InMemorySecureStore();
        final settings = UserSettings(secureStore: store);
        await settings.load();
        await settings.setTransportMode(LiveTransportMode.livekit);
        await settings.setLivekitTokenSourceMode(
          LiveKitTokenSourceMode.developmentServer,
        );
        await settings.setLivekitDevTokenServerId('test-dev-token-server-id');

        final audio = FakeLiveAudioService();
        final engine = _FakeLiveKitRoomEngine();
        final manager = LiveSessionManager(
          settings: settings,
          audio: audio,
          livekitEngine: engine,
        );
        addTearDown(manager.dispose);

        expect(settings.isReady, isTrue);

        final err = await manager.start();
        expect(err, isNull);
        expect(manager.uiState, LiveSessionUiState.listening);
        expect(audio.prepareCalls, 0);
        expect(audio.micStarted, isFalse);

        final sent = manager.sendText('Bonjour LiveKit');
        expect(sent, isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(engine.sentTexts, <String>['Bonjour LiveKit']);
      },
    );

    test(
      'falls back to listen+text mode on Web when microphone is denied or missing',
      () async {
        final store = InMemorySecureStore();
        final settings = UserSettings(secureStore: store);
        await settings.load();
        await settings.setTransportMode(LiveTransportMode.livekit);
        await settings.setLivekitTokenSourceMode(
          LiveKitTokenSourceMode.developmentServer,
        );
        await settings.setLivekitDevTokenServerId('test-dev-token-server-id');

        final audio = FakeLiveAudioService()
          ..permissionGranted = false
          ..lastMicPermissionError =
              'Permission micro refusée par cet aperçu intégré.';
        final engine = _FakeLiveKitRoomEngine();
        final manager = LiveSessionManager(
          settings: settings,
          audio: audio,
          livekitEngine: engine,
          isWebOverride: true,
        );
        addTearDown(manager.dispose);

        final err = await manager.start();
        expect(err, isNull);
        expect(manager.uiState, LiveSessionUiState.listening);
        expect(engine.lastRequest?.enableMicrophone, isFalse);
        expect(manager.errorMessage, contains('Mode texte + audio actif'));
        expect(
          manager.diagnosticsSnapshot.micTrackPhase,
          MediaTrackPhase.inactive,
        );

        final sent = manager.sendText('Message sans micro');
        expect(sent, isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(engine.sentTexts, <String>['Message sans micro']);
      },
    );

    test(
      'refuses connection off-Web when microphone permission is denied',
      () async {
        final store = InMemorySecureStore();
        final settings = UserSettings(secureStore: store);
        await settings.load();
        await settings.setTransportMode(LiveTransportMode.livekit);
        await settings.setLivekitTokenSourceMode(
          LiveKitTokenSourceMode.developmentServer,
        );
        await settings.setLivekitDevTokenServerId('test-dev-token-server-id');

        final audio = FakeLiveAudioService()..permissionGranted = false;
        final engine = _FakeLiveKitRoomEngine();
        final manager = LiveSessionManager(
          settings: settings,
          audio: audio,
          livekitEngine: engine,
          isWebOverride: false,
        );
        addTearDown(manager.dispose);

        final err = await manager.start();
        expect(err, contains('Permission micro refusée'));
        expect(manager.uiState, LiveSessionUiState.error);
        expect(engine.connected, isFalse);
      },
    );
  });
}
