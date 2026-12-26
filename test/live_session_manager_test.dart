import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemini_live/gemini_live.dart';

import 'package:jumia/models/transcript_entry.dart';
import 'package:jumia/services/live_audio_service.dart';
import 'package:jumia/services/live_session_manager.dart';
import 'package:jumia/services/reconnect_policy.dart';
import 'package:jumia/services/user_settings.dart';
import 'package:jumia/services/webrtc/gemini_connection_state.dart'
    show LiveTransportMode;

import 'fakes/fake_live_audio_service.dart';
import 'fakes/in_memory_secure_store.dart';

Future<void> _settle() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

Uint8List _pcm(int sample, int count) {
  final bytes = Uint8List(count * 2);
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < count; i++) {
    data.setInt16(i * 2, sample, Endian.little);
  }
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LiveSessionManager state machine', () {
    late InMemorySecureStore store;
    late UserSettings settings;
    late FakeLiveAudioService audio;
    late LiveSessionManager manager;

    setUp(() async {
      store = InMemorySecureStore();
      settings = UserSettings(secureStore: store);
      await settings.load();
      await settings.setTransportMode(LiveTransportMode.websocket);
      audio = FakeLiveAudioService();
      manager = LiveSessionManager(settings: settings, audio: audio);
      addTearDown(manager.dispose);
    });

    test('refuses to start without an API key', () async {
      final error = await manager.start();
      expect(error, isNotNull);
      expect(error, contains('clé API'));
      expect(manager.uiState, LiveSessionUiState.error);
      expect(manager.errorMessage, isNotNull);
    });

    test('clearError returns to disconnected', () async {
      await manager.start();
      expect(manager.uiState, LiveSessionUiState.error);
      manager.clearError();
      expect(manager.uiState, LiveSessionUiState.disconnected);
      expect(manager.errorMessage, isNull);
    });

    test('initial state is disconnected and transcripts empty', () {
      expect(manager.uiState, LiveSessionUiState.disconnected);
      expect(manager.transcripts, isEmpty);
      expect(manager.isConnected, isFalse);
      expect(LiveSessionManager.defaultModel, 'gemini-4-live');
      expect(manager.model, UserSettings.defaultModel);
    });

    test('sendText is rejected without a live session', () {
      final sent = manager.sendText('Bonjour');
      expect(sent, isFalse);
      expect(manager.errorMessage, isNotNull);
      expect(
        manager.transcripts,
        isEmpty,
        reason: 'a rejected message must not appear as a sent turn',
      );
    });

    test('stop() from disconnected stays disconnected', () async {
      await manager.stop();
      expect(manager.uiState, LiveSessionUiState.disconnected);
    });

    test('suspendForBackground stops mic and playback cleanly', () async {
      await manager.suspendForBackground();
      expect(manager.uiState, LiveSessionUiState.disconnected);
      expect(audio.stopMicCalls, greaterThan(0));
      expect(audio.stopPlaybackCalls, greaterThan(0));
    });
  });

  group('API key lifecycle', () {
    late InMemorySecureStore store;
    late UserSettings settings;
    late FakeLiveAudioService audio;
    late LiveSessionManager manager;

    setUp(() async {
      store = InMemorySecureStore();
      settings = UserSettings(secureStore: store);
      await settings.load();
      audio = FakeLiveAudioService();
      manager = LiveSessionManager(settings: settings, audio: audio);
      addTearDown(manager.dispose);
    });

    test(
      'client is rebuilt when the key changes, dropped when deleted',
      () async {
        expect(manager.clientApiKey, isNull);

        await settings.setApiKey('key-one');
        await _settle();
        expect(manager.clientApiKey, 'key-one');
        expect(manager.controllerForTest, isNotNull);

        await settings.setApiKey('key-two');
        await _settle();
        expect(
          manager.clientApiKey,
          'key-two',
          reason: 'a changed key must never reuse the stale client',
        );

        await settings.setApiKey(null);
        await _settle();
        expect(manager.clientApiKey, isNull);
        expect(manager.controllerForTest, isNull);
        expect(manager.uiState, LiveSessionUiState.disconnected);
      },
    );
  });

  group('Barge-in', () {
    late UserSettings settings;
    late FakeLiveAudioService audio;
    late LiveSessionManager manager;

    setUp(() async {
      settings = UserSettings(secureStore: InMemorySecureStore());
      await settings.load();
      audio = FakeLiveAudioService();
      manager = LiveSessionManager(settings: settings, audio: audio);
      addTearDown(manager.dispose);
      await settings.setApiKey('test-key');
      await _settle();
    });

    LiveServerMessage interruptedMessage() =>
        LiveServerMessage(serverContent: LiveServerContent(interrupted: true));

    LiveServerMessage audioTurnMessage() => LiveServerMessage(
      serverContent: LiveServerContent(
        modelTurn: Content(
          role: 'model',
          parts: [
            Part(
              inlineData: Blob.fromBytes(
                mimeType: 'audio/pcm;rate=24000',
                bytes: _pcm(12000, 240),
              ),
            ),
          ],
        ),
      ),
    );

    test('flushes playback once per interruption edge', () {
      final controller = manager.controllerForTest!;
      expect(audio.flushCount, 0);

      controller.handleServerMessageForTesting(interruptedMessage());
      expect(audio.flushCount, 1);

      // Same interruption level reported again: no second flush.
      controller.handleServerMessageForTesting(interruptedMessage());
      expect(audio.flushCount, 1);

      // New model turn clears the interruption...
      controller.handleServerMessageForTesting(audioTurnMessage());
      expect(controller.isInterrupted, isFalse);

      // ...so the next interruption flushes again.
      controller.handleServerMessageForTesting(interruptedMessage());
      expect(audio.flushCount, 2);
    });
  });

  group('pcmAmplitude', () {
    test('silence yields 0', () {
      expect(pcmAmplitude(Uint8List(1600)), 0);
    });

    test('empty buffer yields 0', () {
      expect(pcmAmplitude(Uint8List(0)), 0);
    });

    test('loud alternating buffer yields high amplitude', () {
      expect(pcmAmplitude(_pcm(20000, 320)), greaterThan(0.9));
    });

    test('quiet buffer stays low (no artificial floor)', () {
      final value = pcmAmplitude(_pcm(1000, 320));
      expect(value, lessThan(0.25));
      expect(value, greaterThan(0.05));
    });

    test('odd trailing byte is ignored, not a crash', () {
      final bytes = Uint8List.fromList([..._pcm(20000, 10), 0xFF]);
      expect(pcmAmplitude(bytes), greaterThan(0.9));
    });
  });

  group('JitteredReconnectPolicy', () {
    test('bounds delays within initialDelay and maxDelay with jitter', () {
      final policy = JitteredReconnectPolicy(
        maxAttempts: 5,
        initialDelay: const Duration(milliseconds: 500),
        maxDelay: const Duration(seconds: 4),
        backoffMultiplier: 2.0,
        jitterRatio: 0.25,
        random: math.Random(42),
      );

      for (var sample = 0; sample < 20; sample++) {
        final d0 = policy.delayForAttempt(0);
        expect(d0.inMilliseconds, inInclusiveRange(500, 625));

        final d1 = policy.delayForAttempt(1);
        expect(d1.inMilliseconds, inInclusiveRange(750, 1250));

        final d10 = policy.delayForAttempt(10);
        expect(d10.inMilliseconds, inInclusiveRange(3000, 4000));
      }
    });

    test('zero jitter returns exact deterministic exponential delay', () {
      final policy = JitteredReconnectPolicy(
        initialDelay: const Duration(milliseconds: 500),
        maxDelay: const Duration(seconds: 8),
        jitterRatio: 0.0,
      );

      expect(policy.delayForAttempt(0), const Duration(milliseconds: 500));
      expect(policy.delayForAttempt(1), const Duration(seconds: 1));
      expect(policy.delayForAttempt(2), const Duration(seconds: 2));
      expect(policy.delayForAttempt(5), const Duration(seconds: 8));
    });
  });

  group('Session lifecycle hardening', () {
    test('wires reconnectPolicy and exposes non-sensitive defaults', () async {
      final settings = UserSettings(secureStore: InMemorySecureStore());
      await settings.load();
      await settings.setApiKey('test-key');
      await settings.setTransportMode(LiveTransportMode.websocket);
      final audio = FakeLiveAudioService();
      final policy = JitteredReconnectPolicy(maxAttempts: 4, jitterRatio: 0.0);
      final manager = LiveSessionManager(
        settings: settings,
        audio: audio,
        reconnectPolicy: policy,
      );
      addTearDown(manager.dispose);
      await _settle();

      expect(manager.maxReconnectAttempts, 4);
      expect(manager.isReconnecting, isFalse);
      expect(manager.reconnectAttempt, 0);
      expect(manager.controllerForTest?.reconnectPolicy, same(policy));
      expect(LiveSessionManager.transportLabel, contains('WebSocket'));
    });

    test('stop() during pending mic permission cancels start()', () async {
      final settings = UserSettings(secureStore: InMemorySecureStore());
      await settings.load();
      await settings.setApiKey('test-key');
      final gate = Completer<bool>();
      final audio = _DelayedPermissionAudio(gate.future);
      final manager = LiveSessionManager(settings: settings, audio: audio);
      addTearDown(manager.dispose);

      final startFuture = manager.start();
      await _settle();
      expect(manager.uiState, LiveSessionUiState.connecting);

      await manager.stop();
      expect(manager.uiState, LiveSessionUiState.disconnected);

      gate.complete(true);
      final result = await startFuture;
      expect(result, isNull);
      expect(manager.uiState, LiveSessionUiState.disconnected);
      expect(audio.micStarted, isFalse);
    });
  });

  group('WebSocket close classification & redaction', () {
    test('keeps transient mobile drops retryable and stops fatal errors', () {
      // Transient (must keep auto-reconnecting on Android Wi-Fi/4G drops)
      expect(isNonRetryableWsClose(1001, 'Going away'), isFalse);
      expect(isNonRetryableWsClose(1006, 'Abnormal closure'), isFalse);
      expect(isNonRetryableWsClose(1011, 'Internal server error'), isFalse);
      expect(isNonRetryableWsClose(1012, 'Service restart'), isFalse);
      expect(isNonRetryableWsClose(1013, 'Try again later'), isFalse);
      expect(isNonRetryableWsClose(1014, 'Bad gateway'), isFalse);
      expect(isNonRetryableWsClose(1000, 'Normal'), isFalse);
      expect(isNonRetryableWsClose(null, null), isFalse);

      // Fatal / config errors (must not loop)
      expect(isNonRetryableWsClose(1002, 'Protocol error'), isTrue);
      expect(isNonRetryableWsClose(1003, 'Unsupported data'), isTrue);
      expect(isNonRetryableWsClose(1007, 'Invalid argument'), isTrue);
      expect(isNonRetryableWsClose(1008, 'Policy violation'), isTrue);
      expect(isNonRetryableWsClose(4001, 'Custom fatal'), isTrue);
      expect(
        isNonRetryableWsClose(1011, 'GEMINI_API_KEY not configured on server'),
        isTrue,
      );
      expect(isNonRetryableWsClose(1011, 'Upstream HTTP 403'), isTrue);
      expect(isNonRetryableWsClose(1011, 'Quota exceeded'), isTrue);
    });

    test('formats clear messages and redacts sensitive secrets', () {
      expect(
        formatWsCloseMessage(1007, 'Invalid field foo'),
        contains('code 1007'),
      );
      expect(
        formatWsCloseMessage(1008, 'Model not found'),
        contains('code 1008'),
      );
      expect(
        formatWsCloseMessage(1011, 'GEMINI_API_KEY not configured on server'),
        contains('GEMINI_API_KEY'),
      );

      final redacted = formatWsCloseMessage(
        1008,
        'Rejected key=AIzaSySecret1234567890abcdef and ?access_token=tok999 '
            'auth_tokens/ephem_abc',
      );
      expect(redacted, isNot(contains('AIzaSySecret1234567890abcdef')));
      expect(redacted, isNot(contains('tok999')));
      expect(redacted, isNot(contains('ephem_abc')));
      expect(redacted, contains('[REDACTED]'));
    });
  });
}

class _DelayedPermissionAudio extends FakeLiveAudioService {
  _DelayedPermissionAudio(this._permission);

  final Future<bool> _permission;

  @override
  Future<bool> ensureMicPermission() => _permission;
}
