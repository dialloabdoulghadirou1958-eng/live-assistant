import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:jumia/services/user_settings.dart';

import 'fakes/in_memory_secure_store.dart';

void main() {
  late InMemorySecureStore store;
  late UserSettings settings;

  setUp(() {
    store = InMemorySecureStore();
    settings = UserSettings(secureStore: store);
  });

  group('UserSettings (API key lifecycle)', () {
    test('starts with no key and reports loaded', () async {
      await settings.load();
      expect(settings.hasApiKey, isFalse);
      expect(settings.loaded, isTrue);
    });

    test('saving a key writes it to the secure store only', () async {
      await settings.load();
      await settings.setApiKey('test-key-123');
      expect(settings.hasApiKey, isTrue);
      // Key lives in secure storage, not anywhere else.
      expect(await store.read('gemini_api_key'), 'test-key-123');
    });

    test('deleting the key removes it from secure storage', () async {
      await settings.load();
      await settings.setApiKey('test-key-123');
      await settings.setApiKey(null);
      expect(settings.hasApiKey, isFalse);
      expect(await store.read('gemini_api_key'), isNull);
    });

    test('onApiKeyChanged fires with the new value', () async {
      String? changed;
      final settings2 = UserSettings(
        secureStore: store,
        onApiKeyChanged: (k) => changed = k,
      );
      await settings2.load();
      await settings2.setApiKey('abc');
      expect(changed, 'abc');
      await settings2.setApiKey(null);
      expect(changed, isNull);
    });

    test('key test flags invalid keys without storing them', () async {
      await settings.load();
      // A syntactically impossible key fails the real Google check; the
      // network call is expected to fail in CI -> validator returns false.
      final ok = await settings.testApiKey('not-a-real-key');
      expect(ok, isFalse);
      expect(
        settings.hasApiKey,
        isFalse,
        reason: 'a failed test must never persist the key',
      );
      expect(settings.lastKeyTestSucceeded, isFalse);
    });

    test('voice, language and theme persist through the store', () async {
      await settings.load();
      await settings.setVoice('Fola');
      await settings.setLanguage('en-US');
      await settings.setThemeMode(ThemeMode.dark);
      final reloaded = UserSettings(secureStore: store);
      await reloaded.load();
      expect(reloaded.voice, 'Fola');
      expect(reloaded.language, 'en-US');
      expect(reloaded.themeMode, ThemeMode.dark);
    });

    test('legacy 3.8 preference migrates to the Free-tier Gemini 4 model', () async {
      await store.write('gemini_live_model', 'gemini-3.8-live');
      await store.write('gemini_voice', 'Puck');

      final migrated = UserSettings(secureStore: store);
      await migrated.load();

      expect(migrated.model, 'gemini-4-live');
      expect(migrated.voice, 'Puck');
    });

    test('voice choices follow the selected model', () async {
      await settings.load();
      expect(settings.availableVoices.keys, contains('Fola'));
      expect(settings.availableVoices.keys, isNot(contains('Puck')));

      await settings.setModel('gemini-4-live');
      expect(settings.voice, 'Puck');
      expect(settings.availableVoices.keys, contains('Puck'));

      await settings.setModel('gemini-live-1');
      expect(settings.voice, 'Fola');
      expect(settings.availableVoices.keys, contains('Fola'));
    });

    test('model selection persists through the store', () async {
      await settings.load();
      expect(settings.model, UserSettings.defaultModel);
      await settings.setModel('gemini-4-live');
      expect(settings.model, 'gemini-4-live');
      expect(await store.read('gemini_live_model'), 'gemini-4-live');

      final reloaded = UserSettings(secureStore: store);
      await reloaded.load();
      expect(reloaded.model, 'gemini-4-live');
    });

    test('model selection accepts every known secondary model', () async {
      await settings.load();
      for (final id in UserSettings.knownModels.keys) {
        await settings.setModel(id);
        expect(settings.model, id);
      }
    });

    test('model falls back to default for unknown values', () async {
      await settings.load();
      await settings.setModel('gemini-4-live');
      await settings.setModel('inconnu');
      expect(settings.model, UserSettings.defaultModel);
    });

    test('system instruction falls back to default when blank', () async {
      await settings.load();
      await settings.setSystemInstruction('   ');
      expect(settings.systemInstruction, UserSettings.defaultSystemInstruction);
      await settings.setSystemInstruction('Réponds toujours en rimes.');
      expect(settings.systemInstruction, 'Réponds toujours en rimes.');
    });
  });
}
