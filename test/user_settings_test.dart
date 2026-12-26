import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:jumia/services/user_settings.dart';
import 'package:jumia/services/webrtc/gemini_connection_state.dart'
    show LiveTransportMode;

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
      await settings.setVoice('Kore');
      await settings.setLanguage('en-US');
      await settings.setThemeMode(ThemeMode.dark);
      final reloaded = UserSettings(secureStore: store);
      await reloaded.load();
      expect(reloaded.voice, 'Kore');
      expect(reloaded.language, 'en-US');
      expect(reloaded.themeMode, ThemeMode.dark);
    });

    test('model selection persists through the store', () async {
      await settings.load();
      expect(settings.model, UserSettings.defaultModel);
      await settings.setModel('gemini-live-1');
      expect(settings.model, 'gemini-live-1');
      expect(await store.read('gemini_live_model'), 'gemini-live-1');

      final reloaded = UserSettings(secureStore: store);
      await reloaded.load();
      expect(reloaded.model, 'gemini-live-1');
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
      await settings.setModel('gemini-live-1');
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

    test('defaults to LiveKit WebRTC on fresh installs', () async {
      await settings.load();
      expect(settings.transportMode, LiveTransportMode.livekit);
    });

    test('preserves explicitly saved transport preference across reload', () async {
      await store.write('gemini_transport_mode', 'websocket');
      final reloaded = UserSettings(secureStore: store);
      await reloaded.load();
      expect(reloaded.transportMode, LiveTransportMode.websocket);
      expect(await store.read('gemini_transport_mode_explicit'), 'true');

      await reloaded.setTransportMode(LiveTransportMode.webrtc);
      final reloadedAgain = UserSettings(secureStore: store);
      await reloadedAgain.load();
      expect(reloadedAgain.transportMode, LiveTransportMode.webrtc);
    });

    test('falls back to LiveKit WebRTC when saved transport is unknown', () async {
      await store.write('gemini_transport_mode', 'legacy_unknown');
      final reloaded = UserSettings(secureStore: store);
      await reloaded.load();
      expect(reloaded.transportMode, LiveTransportMode.livekit);
    });

    test('defaults LiveKit token provisioning to DevelopmentTokenSource without endpoint dependency', () async {
      await settings.load();
      expect(
        settings.livekitTokenSourceMode,
        LiveKitTokenSourceMode.developmentServer,
      );
      expect(
        settings.effectiveLivekitDevTokenServerId,
        UserSettings.defaultDevTokenServerId,
      );
      expect(settings.hasLiveKitTokenConfiguration, isTrue);

      await settings.setLivekitTokenEndpointUrl(
        'https://legacy.example.com/api/livekit/token',
      );
      expect(
        settings.effectiveLivekitDevTokenServerId,
        UserSettings.defaultDevTokenServerId,
      );

      await settings.setLivekitDevTokenServerId('override-token-server-id');
      expect(
        settings.effectiveLivekitDevTokenServerId,
        'override-token-server-id',
      );
      expect(settings.hasLiveKitTokenConfiguration, isTrue);
    });
  });
}
