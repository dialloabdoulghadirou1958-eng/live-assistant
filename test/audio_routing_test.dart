import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';

import 'package:jumia/services/audio_echo_guard.dart';
import 'package:jumia/services/live_audio_service.dart';
import 'package:jumia/services/live_session_manager.dart';
import 'package:jumia/services/network_profile.dart';
import 'package:jumia/services/user_settings.dart';
import 'package:jumia/services/webrtc/gemini_diagnostics.dart';
import 'package:jumia/services/webrtc/gemini_connection_state.dart'
    show LiveTransportMode;
import 'package:jumia/services/webrtc/gemini_webrtc_engine.dart';
import 'package:jumia/services/webrtc/gemini_webrtc_transport.dart';
import 'package:jumia/services/webrtc/local_gemini_backend.dart';

import 'fakes/fake_live_audio_service.dart';
import 'fakes/in_memory_secure_store.dart';

class _TrackingWebRtcEngine implements GeminiWebRtcEngine {
  bool? lastPreferSpeaker;
  final List<bool> speakerChanges = [];

  @override
  Future<String> prepareOffer({
    required List<Map<String, dynamic>> iceServers,
    required GeminiWebRtcEngineCallbacks callbacks,
    Duration iceGatheringTimeout = const Duration(seconds: 4),
    bool preferSpeaker = true,
    OpusTuningConfig? opusConfig,
  }) async {
    lastPreferSpeaker = preferSpeaker;
    throw StateError('stop after prepareOffer');
  }

  @override
  Future<void> applyAnswer(String sdpAnswer) async {}

  @override
  Future<void> sendEvent(String jsonPayload) async {}

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {}

  @override
  Future<bool> setMaxAudioBitrate(int maxBitrateBps) async => true;

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    speakerChanges.add(enabled);
  }

  @override
  Future<WebRtcMediaStats?> getMediaStats() async => null;

  @override
  Future<void> close() async {}
}

void main() {
  group('UserSettings audio routing defaults & persistence', () {
    test(
      'defaults speakerphoneEnabled and webBrowserSpeakerFix to true',
      () async {
        final store = InMemorySecureStore();
        final settings = UserSettings(secureStore: store);
        await settings.load();

        expect(settings.speakerphoneEnabled, isTrue);
        expect(settings.webBrowserSpeakerFix, isTrue);

        await settings.setSpeakerphoneEnabled(false);
        await settings.setWebBrowserSpeakerFix(false);

        final reloaded = UserSettings(secureStore: store);
        await reloaded.load();
        expect(reloaded.speakerphoneEnabled, isFalse);
        expect(reloaded.webBrowserSpeakerFix, isFalse);
      },
    );
  });

  group('shouldBypassWebVoiceProcessing', () {
    test(
      'only bypasses browser AEC on Android Web when both flags are true',
      () {
        expect(
          shouldBypassWebVoiceProcessing(
            isWeb: true,
            platform: TargetPlatform.android,
            speakerphoneEnabled: true,
            webBrowserSpeakerFix: true,
          ),
          isTrue,
        );
        expect(
          shouldBypassWebVoiceProcessing(
            isWeb: false,
            platform: TargetPlatform.android,
            speakerphoneEnabled: true,
            webBrowserSpeakerFix: true,
          ),
          isFalse,
        );
        expect(
          shouldBypassWebVoiceProcessing(
            isWeb: true,
            platform: TargetPlatform.iOS,
            speakerphoneEnabled: true,
            webBrowserSpeakerFix: true,
          ),
          isFalse,
        );
        expect(
          shouldBypassWebVoiceProcessing(
            isWeb: true,
            platform: TargetPlatform.android,
            speakerphoneEnabled: false,
            webBrowserSpeakerFix: true,
          ),
          isFalse,
        );
        expect(
          shouldBypassWebVoiceProcessing(
            isWeb: true,
            platform: TargetPlatform.android,
            speakerphoneEnabled: true,
            webBrowserSpeakerFix: false,
          ),
          isFalse,
        );
      },
    );
  });

  group('AudioEchoGuard', () {
    test(
      'silences outgoing mic PCM while model speaks and during hold tail',
      () {
        var now = DateTime(2026, 12, 23, 12, 0, 0);
        final guard = AudioEchoGuard(
          holdDuration: const Duration(milliseconds: 650),
          clock: () => now,
        );

        final speechChunk = Uint8List.fromList([10, 20, 30, 40]);

        // Idle: passes through untouched.
        expect(
          guard.filterOutgoingPcm(
            speechChunk,
            enabled: true,
            modelSpeaking: false,
          ),
          same(speechChunk),
        );

        // Model audio arrives: engages echo gate for 650 ms.
        guard.notifyModelAudio(amplitude: 0.4);
        expect(guard.isGated, isTrue);

        final gated = guard.filterOutgoingPcm(
          speechChunk,
          enabled: true,
          modelSpeaking: false,
        );
        expect(gated.length, speechChunk.length);
        expect(gated.every((b) => b == 0), isTrue);

        // Within hold tail (500 ms): still gated.
        now = now.add(const Duration(milliseconds: 500));
        expect(guard.isGated, isTrue);

        // After hold tail (650 ms+): user voice passes through again.
        now = now.add(const Duration(milliseconds: 200));
        expect(guard.isGated, isFalse);
        expect(
          guard.filterOutgoingPcm(
            speechChunk,
            enabled: true,
            modelSpeaking: false,
          ),
          same(speechChunk),
        );
      },
    );

    test('passes outgoing mic PCM untouched when disabled (hardware AEC)', () {
      final guard = AudioEchoGuard();
      guard.notifyModelAudio(amplitude: 0.9);
      final speechChunk = Uint8List.fromList([1, 2, 3, 4]);

      expect(
        guard.filterOutgoingPcm(
          speechChunk,
          enabled: false,
          modelSpeaking: true,
        ),
        same(speechChunk),
      );
    });

    test('reset immediately releases gate on barge-in', () {
      final guard = AudioEchoGuard();
      guard.notifyModelAudio(amplitude: 0.8);
      expect(guard.isGated, isTrue);
      guard.reset();
      expect(guard.isGated, isFalse);
    });
  });

  group('LiveSessionManager audio routing sync', () {
    test(
      'syncs speakerphone across settings, audio service, and WebRTC',
      () async {
        final settings = UserSettings(secureStore: InMemorySecureStore());
        await settings.load();
        await settings.setTransportMode(LiveTransportMode.webrtc);
        final audio = FakeLiveAudioService();
        final diagnostics = GeminiDiagnostics();
        final backend = LocalGeminiBackend(
          apiKeyProvider: () => 'dev-key',
          diagnostics: diagnostics,
        );
        final engine = _TrackingWebRtcEngine();
        final transport = GeminiWebRTCTransport(
          backend: backend,
          diagnostics: diagnostics,
          engineFactory: () => engine,
        );
        final manager = LiveSessionManager(
          settings: settings,
          audio: audio,
          backendClient: backend,
          webrtcTransport: transport,
          diagnostics: diagnostics,
          isWebOverride: true,
          platformOverride: TargetPlatform.android,
        );

        expect(manager.speakerphoneOn, isTrue);
        expect(manager.isWebAndroidSpeakerWorkaroundActive, isTrue);
        expect(manager.useVoiceProcessing, isFalse);

        await manager.setSpeakerphoneOn(false);
        expect(settings.speakerphoneEnabled, isFalse);
        expect(audio.speakerphoneOn, isFalse);
        expect(transport.speakerphoneOn, isFalse);
        expect(manager.isWebAndroidSpeakerWorkaroundActive, isFalse);
        expect(manager.useVoiceProcessing, isTrue);

        await settings.setSpeakerphoneEnabled(true);
        await Future<void>.delayed(Duration.zero);
        expect(audio.speakerphoneOn, isTrue);
        expect(transport.speakerphoneOn, isTrue);
        expect(manager.useVoiceProcessing, isFalse);

        manager.dispose();
        transport.dispose();
        await backend.dispose();
        diagnostics.dispose();
        await audio.dispose();
      },
    );

    test(
      'pre-warms audio session on start before permission resolution',
      () async {
        final settings = UserSettings(secureStore: InMemorySecureStore());
        await settings.load();
        await settings.setApiKey('dev-key');
        await settings.setTransportMode(LiveTransportMode.websocket);
        final audio = FakeLiveAudioService()..permissionGranted = false;
        final manager = LiveSessionManager(settings: settings, audio: audio);

        await manager.start();
        expect(audio.prepareCalls, 1);

        manager.dispose();
        await audio.dispose();
      },
    );
  });

  group('Pcm16ByteAligner', () {
    test('preserves 16-bit alignment across split odd-byte chunks', () {
      final aligner = Pcm16ByteAligner();

      // Even fast path returns same buffer untouched.
      final even = Uint8List.fromList([1, 2, 3, 4]);
      expect(aligner.align(even), same(even));

      // Split 3 samples ([10,20, 30,40, 50,60]) across 3 odd-sized chunks.
      expect(aligner.align(Uint8List.fromList([10, 20, 30])), [10, 20]);
      expect(aligner.align(Uint8List.fromList([40, 50])), [30, 40]);
      expect(aligner.align(Uint8List.fromList([60])), [50, 60]);

      // Reset drops any dangling odd byte cleanly on barge-in flush.
      expect(aligner.align(Uint8List.fromList([99])), isEmpty);
      aligner.reset();
      expect(aligner.align(Uint8List.fromList([1, 2])), [1, 2]);
    });
  });
}
