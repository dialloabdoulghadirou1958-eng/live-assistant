import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemini_live/gemini_live.dart';

import 'package:jumia/models/transcript_entry.dart';
import 'package:jumia/services/live_audio_service.dart';
import 'package:jumia/services/live_session_manager.dart';
import 'package:jumia/services/user_settings.dart';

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
      expect(LiveSessionManager.defaultModel, 'gemini-3.8-live');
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
        expect(manager.connectionMetrics, isNotNull);
        expect(manager.isReconnecting, isFalse);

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
}
