import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gemini_live/gemini_live.dart';

import 'package:jumia/app/theme.dart';
import 'package:jumia/models/conversation_record.dart';
import 'package:jumia/models/transcript_entry.dart' show LiveSessionUiState;
import 'package:jumia/screens/api_key_setup_screen.dart';
import 'package:jumia/screens/home_screen.dart';
import 'package:jumia/screens/settings_screen.dart';
import 'package:jumia/services/conversation_history_store.dart';
import 'package:jumia/services/live_session_manager.dart';
import 'package:jumia/services/user_settings.dart';
import 'package:jumia/widgets/history_sheet.dart';
import 'package:jumia/widgets/mic_key.dart';
import 'package:jumia/widgets/status_line.dart';
import 'package:jumia/widgets/studio_button.dart';
import 'package:jumia/widgets/transcript_entry.dart';
import 'package:jumia/widgets/transcript_sheet.dart';
import 'package:jumia/widgets/voice_orb.dart';

import 'fakes/fake_live_audio_service.dart';
import 'fakes/in_memory_secure_store.dart';

Widget _wrap(Widget child) => MaterialApp(theme: AppTheme.light(), home: child);

Widget _wrapMode(Widget child, ThemeMode mode) => MaterialApp(
  theme: AppTheme.light(),
  darkTheme: AppTheme.dark(),
  themeMode: mode,
  home: child,
);

void _usePhoneViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('StatusLine', () {
    for (final state in LiveSessionUiState.values) {
      testWidgets('renders state $state', (tester) async {
        await tester.pumpWidget(
          _wrap(
            Scaffold(
              body: Center(child: StatusLine(state: state)),
            ),
          ),
        );
        expect(find.byType(StatusLine), findsOneWidget);
      });
    }
  });

  group('VoiceOrb', () {
    for (final state in LiveSessionUiState.values) {
      testWidgets('paints without exception in $state', (tester) async {
        await tester.pumpWidget(
          _wrap(
            Scaffold(
              backgroundColor: state == LiveSessionUiState.error
                  ? const Color(0xFF0B0A09)
                  : null,
              body: Center(child: VoiceOrb(state: state, size: 180)),
            ),
          ),
        );
        // One or two frames so the ticker samples the painter.
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull);
      });
    }

    test('OrbFrame transitions smoothly without phase jumps after idle', () {
      final frame = OrbFrame();
      // Simulate 60 seconds of calm idle session.
      var t = 0.0;
      for (var i = 0; i < 60 * 60; i++) {
        t += 1 / 60;
        frame.advance(t);
      }

      final prevWave = frame.wavePhase;
      final prevSecondary = frame.secondaryPhase;
      final prevFold = frame.foldPhase;
      final prevCore = frame.corePhase;
      final prevRim = frame.rimAngle;

      // Sudden loud speech onset (both model speaking + amplitude spike).
      frame.speakingTarget = 1.0;
      frame.raw = 1.0;
      t += 1 / 60;
      frame.advance(t);

      // Must advance only by dt * smoothedSpeed (~0.014 rad), never jump by t.
      expect((frame.wavePhase - prevWave).abs(), lessThan(0.05));
      expect((frame.secondaryPhase - prevSecondary).abs(), lessThan(0.05));
      expect((frame.foldPhase - prevFold).abs(), lessThan(0.05));
      expect((frame.corePhase - prevCore).abs(), lessThan(0.05));
      expect((frame.rimAngle - prevRim).abs(), lessThan(0.05));

      // Two-stage damped envelope stays velvety on first 33ms of onset.
      t += 1 / 60;
      frame.advance(t);
      expect(frame.level, lessThan(0.15));

      // After ~800ms it rises naturally near peak without teleporting.
      for (var i = 0; i < 50; i++) {
        t += 1 / 60;
        frame.advance(t);
      }
      expect(frame.level, greaterThan(0.85));
      expect(frame.speakingMix, greaterThan(0.90));
      frame.dispose();
    });
  });

  group('ConnectedComposerDock', () {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      for (final size in [
        const Size(320, 640),
        const Size(390, 844),
        const Size(1440, 900),
      ]) {
        testWidgets('renders cleanly at ${size.width}x${size.height} in $mode', (
          tester,
        ) async {
          _usePhoneViewport(tester, size);
          final controller = TextEditingController();
          final amp = ValueNotifier<double>(0.35);
          addTearDown(() {
            controller.dispose();
            amp.dispose();
          });

          var sent = 0;
          var stopped = 0;

          await tester.pumpWidget(
            _wrapMode(
              Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConnectedComposerDock(
                    controller: controller,
                    enabled: true,
                    onSend: () => sent++,
                    onToggle: () => stopped++,
                    amplitude: amp,
                  ),
                ),
              ),
              mode,
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull);
          expect(find.text('Écrire à Gemini…'), findsOneWidget);
          expect(find.byType(MicKey), findsOneWidget);

          // Stop trigger works cleanly.
          await tester.tap(find.bySemanticsLabel('Arrêter la conversation'));
          await tester.pump();
          expect(stopped, 1);

          // Typing enables send action.
          await tester.enterText(find.byType(TextField), 'Salut Gemini');
          await tester.pump(const Duration(milliseconds: 220));
          await tester.tap(find.bySemanticsLabel('Envoyer le message'));
          await tester.pump();
          expect(sent, 1);
        });
      }
    }
  });

  group('TranscriptEntry', () {
    testWidgets('user and model render distinct labels', (tester) async {
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              TranscriptEntry(
                item: LiveTranscriptItem(
                  role: 'user',
                  text: 'Bonjour Gemini',
                  timestamp: DateTime.now(),
                ),
              ),
              TranscriptEntry(
                item: LiveTranscriptItem(
                  role: 'model',
                  text: 'Bonjour ! Comment puis-je aider ?',
                  timestamp: DateTime.now(),
                ),
              ),
            ],
          ),
        ),
      );
      // Diapason spec: labels stay uppercase, Gemini in accent.
      expect(find.text('VOUS'), findsOneWidget);
      expect(find.text('GEMINI'), findsOneWidget);
      expect(find.text('Bonjour Gemini'), findsOneWidget);
      expect(find.text('Bonjour ! Comment puis-je aider ?'), findsOneWidget);
    });
  });

  group('ApiKeySetupScreen', () {
    testWidgets('shows an error when saving an empty key', (tester) async {
      final settings = UserSettings(secureStore: InMemorySecureStore());
      await tester.pumpWidget(_wrap(ApiKeySetupScreen(settings: settings)));
      // Let staggered-entrance timers fire so none is left pending.
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(find.text('Commencer'));
      await tester.pump();
      await tester.tap(find.text('Commencer'));
      await tester.pump();
      expect(find.text('Saisissez votre clé API Gemini.'), findsOneWidget);
      expect(settings.hasApiKey, isFalse);
    });

    testWidgets('hides the key input with the visibility toggle', (
      tester,
    ) async {
      final settings = UserSettings(secureStore: InMemorySecureStore());
      await tester.pumpWidget(_wrap(ApiKeySetupScreen(settings: settings)));

      // Let staggered-entrance timers fire so none is left pending.
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(find.byType(TextField).first);
      await tester.pump();
      await tester.enterText(
        find.byType(TextField).first,
        'AIzaFakeKeyForWidgetTest',
      );
      final editable = tester.widget<EditableText>(
        find.byType(EditableText).first,
      );
      expect(editable.obscureText, isTrue);

      // Obscured initially: the affordance shown is "visibility_off".
      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      await tester.pump();
      final editableAfter = tester.widget<EditableText>(
        find.byType(EditableText).first,
      );
      expect(editableAfter.obscureText, isFalse);
    });
  });

  group('Diapason layout on narrow phones (no overflow)', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('HomeScreen renders at 320x640 in $mode', (tester) async {
        _usePhoneViewport(tester, const Size(320, 640));
        final settings = UserSettings(secureStore: InMemorySecureStore());
        await settings.setApiKey('AIzaFakeKeyForWidgetTest');
        final audio = FakeLiveAudioService();
        final manager = LiveSessionManager(settings: settings, audio: audio);
        addTearDown(() async {
          manager.dispose();
          await audio.dispose();
        });

        await tester.pumpWidget(
          _wrapMode(HomeScreen(manager: manager, settings: settings), mode),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(find.byType(VoiceOrb), findsOneWidget);
        expect(find.text('Parlez librement'), findsOneWidget);
        expect(find.byType(MicKey), findsOneWidget);
        expect(find.text('Touchez pour parler'), findsOneWidget);

        // No composer when disconnected.
        expect(find.byType(TextField), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('SettingsScreen renders at 320x640 in $mode', (tester) async {
        _usePhoneViewport(tester, const Size(320, 640));
        final settings = UserSettings(secureStore: InMemorySecureStore());
        await settings.setApiKey('AIzaFakeKeyForWidgetTest');
        addTearDown(settings.dispose);

        await tester.pumpWidget(
          _wrapMode(SettingsScreen(settings: settings), mode),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.text('Paramètres'), findsOneWidget);

        // Scroll through Theme selector and About section.
        await tester.drag(find.byType(ListView), const Offset(0, -1800));
        await tester.pump();
        await tester.drag(find.byType(ListView), const Offset(0, -1800));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Sombre'), findsOneWidget);
        expect(find.textContaining('gemini-4-live'), findsWidgets);
      });

      testWidgets('ApiKeySetupScreen renders at 320x640 in $mode', (
        tester,
      ) async {
        _usePhoneViewport(tester, const Size(320, 640));
        final settings = UserSettings(secureStore: InMemorySecureStore());
        addTearDown(settings.dispose);

        await tester.pumpWidget(
          _wrapMode(ApiKeySetupScreen(settings: settings), mode),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(find.text('Commencer'), findsOneWidget);
        expect(find.text('gemini-4-live'), findsOneWidget);
      });
    }
  });

  group('TranscriptSheet', () {
    testWidgets('shows empty state when no messages exist', (tester) async {
      final settings = UserSettings(secureStore: InMemorySecureStore());
      final audio = FakeLiveAudioService();
      final manager = LiveSessionManager(settings: settings, audio: audio);
      addTearDown(() async {
        manager.dispose();
        await audio.dispose();
      });

      await tester.pumpWidget(
        _wrap(Scaffold(body: TranscriptSheet(manager: manager))),
      );
      expect(find.text('Transcription'), findsOneWidget);
      expect(find.text('Aucune conversation en mémoire'), findsOneWidget);
    });
  });

  group('HistorySheet & New Chat', () {
    testWidgets('renders empty state and archived conversations cleanly', (
      tester,
    ) async {
      final store = InMemorySecureStore();
      final settings = UserSettings(secureStore: store);
      final history = ConversationHistoryStore(secureStore: store);
      await history.load();
      final audio = FakeLiveAudioService();
      final manager = LiveSessionManager(
        settings: settings,
        audio: audio,
        historyStore: history,
      );
      addTearDown(() async {
        manager.dispose();
        await audio.dispose();
      });

      await tester.pumpWidget(
        _wrap(Scaffold(body: HistorySheet(manager: manager))),
      );
      expect(find.text('Historique'), findsOneWidget);
      expect(find.text('Aucune conversation enregistrée'), findsOneWidget);

      await history.saveRecord(
        ConversationRecord(
          id: 'c-1',
          title: 'Idée de recette rapide',
          createdAt: DateTime(2026, 12, 23, 12, 0),
          updatedAt: DateTime(2026, 12, 23, 12, 1),
          model: 'gemini-live-1',
          transport: 'webrtc',
          messages: [
            ConversationMessage(
              role: 'user',
              text: 'Donne-moi une idée de recette rapide',
              timestamp: DateTime(2026, 12, 23, 12, 0),
            ),
          ],
        ),
      );
      await tester.pump();
      expect(find.text('Idée de recette rapide'), findsOneWidget);

      await tester.tap(find.text('Idée de recette rapide'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Donne-moi une idée de recette rapide'),
        findsAtLeastNWidgets(1),
      );
    });

    testWidgets(
      'HomeScreen exposes Nouveau chat & Historique without overflow',
      (tester) async {
        _usePhoneViewport(tester, const Size(320, 640));
        final settings = UserSettings(secureStore: InMemorySecureStore());
        await settings.setApiKey('AIzaFakeKeyForWidgetTest');
        final audio = FakeLiveAudioService();
        final manager = LiveSessionManager(settings: settings, audio: audio);
        addTearDown(() async {
          manager.dispose();
          await audio.dispose();
        });

        await tester.pumpWidget(
          _wrapMode(
            HomeScreen(manager: manager, settings: settings),
            ThemeMode.dark,
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel('Nouveau chat'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Ouvrir l’historique des conversations'),
          findsOneWidget,
        );

        await tester.tap(find.bySemanticsLabel('Nouveau chat'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Nouveau chat prêt.'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('StudioButton', () {
    testWidgets('invokes callback when enabled and ignores taps when loading', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: Center(
              child: StudioButton(label: 'Continuer', onPressed: () => taps++),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Continuer'));
      expect(taps, 1);

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: Center(
              child: StudioButton(
                label: 'Continuer',
                loading: true,
                onPressed: () => taps++,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Continuer'));
      expect(taps, 1);
    });
  });

  group('AppTheme', () {
    test('provides light and dark themes with Material 3', () {
      expect(AppTheme.light().useMaterial3, isTrue);
      expect(AppTheme.dark().useMaterial3, isTrue);
      expect(AppTheme.light().colorScheme.brightness, Brightness.light);
      expect(AppTheme.dark().colorScheme.brightness, Brightness.dark);
      expect(AppColors.light.accent, isNot(AppColors.dark.accent));
    });
  });
}
