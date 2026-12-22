import 'package:flutter_test/flutter_test.dart';
import 'package:gemini_live/gemini_live.dart';

import 'package:jumia/services/live_connect_config.dart';
import 'package:jumia/services/user_settings.dart';

import 'fakes/in_memory_secure_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('buildLiveConnectParameters', () {
    late UserSettings settings;

    setUp(() async {
      settings = UserSettings(secureStore: InMemorySecureStore());
      await settings.load();
      await settings.setVoice('Kore');
      await settings.setLanguage('fr-CA');
    });

    test('targets the default model with AUDIO responses', () {
      final params = buildLiveConnectParameters(
        settings: settings,
        callbacks: const LiveCallbacks(),
      );

      expect(params.model, 'gemini-3.8-live');
      expect(params.model, UserSettings.defaultModel);
      expect(params.config?.responseModalities, contains(Modality.AUDIO));
      expect(params.sessionResumption, isNotNull);
      expect(params.sessionResumption?.transparent, isTrue);
    });

    test('supports the legacy Gemini 4 Live model as a fallback', () async {
      await settings.setModel('gemini-4-live');
      expect(settings.model, 'gemini-4-live');

      final params = buildLiveConnectParameters(
        settings: settings,
        callbacks: const LiveCallbacks(),
      );

      expect(params.model, 'gemini-4-live');
    });

    test('can explicitly select the recommended Gemini Live 1 model', () async {
      await settings.setModel('gemini-3.8-live');
      expect(settings.model, 'gemini-3.8-live');

      final params = buildLiveConnectParameters(
        settings: settings,
        callbacks: const LiveCallbacks(),
      );

      expect(params.model, 'gemini-3.8-live');
    });

    test('unknown stored models fall back to the default', () async {
      await settings.setModel('not-a-real-model');
      expect(settings.model, UserSettings.defaultModel);
    });

    test(
      'speech config emits exactly one voice field (prebuilt_voice_config)',
      () {
        final params = buildLiveConnectParameters(
          settings: settings,
          callbacks: const LiveCallbacks(),
        );

        final speech = params.config?.speechConfig ?? params.speechConfig;
        expect(speech, isNotNull);
        final json = speech!.toJson();

        // The package's SpeechConfig.fromVoice() sets voice at three levels,
        // which conflicts with the API oneof and kills the session (1007).
        // Our config must contain only prebuilt_voice_config.voice_name.
        expect(json.containsKey('voice'), isFalse);
        final voiceConfig = json['voice_config'] as Map<String, dynamic>;
        expect(voiceConfig.containsKey('voice'), isFalse);
        expect(voiceConfig['prebuilt_voice_config']['voice_name'], 'Kore');
        expect(json['language_code'], 'fr-CA');
      },
    );

    test(
      'input and output audio transcriptions are enabled (empty config)',
      () {
        final params = buildLiveConnectParameters(
          settings: settings,
          callbacks: const LiveCallbacks(),
        );

        expect(params.inputAudioTranscription, isNotNull);
        expect(params.inputAudioTranscription!.toJson(), isEmpty);
        expect(params.outputAudioTranscription, isNotNull);
        expect(params.outputAudioTranscription!.toJson(), isEmpty);
      },
    );

    test('system instruction comes from settings', () {
      final params = buildLiveConnectParameters(
        settings: settings,
        callbacks: const LiveCallbacks(),
      );

      expect(
        params.systemInstruction?.parts?.single.text,
        UserSettings.defaultSystemInstruction,
      );
    });
  });
}
