import 'package:flutter/services.dart'
    show DeviceOrientation, SystemChrome, SystemUiMode, SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import 'app/theme.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'services/audio_service.dart';
import 'services/conversation_history_store.dart';
import 'services/live_audio_service.dart';
import 'services/live_session_manager.dart';
import 'services/secure_store.dart';
import 'services/user_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  } catch (_) {}
  try {
    // Une conversation vocale est une expérience portrait : on verrouille
    // l'orientation pour éviter de couper le micro/pied de lecture lors d'une
    // rotation accidentelle.
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  } catch (_) {}

  final secureStore = FlutterSecureStore();
  final settings = UserSettings(secureStore: secureStore);
  final historyStore = ConversationHistoryStore(secureStore: secureStore);

  try {
    await Future.wait([
      settings.load(),
      historyStore.load(),
    ]).timeout(const Duration(milliseconds: 2600));
  } catch (_) {
    // Bounded startup: if IndexedDB or network probe takes longer than 2.6s,
    // continue to runApp immediately. UserSettings and history will finish
    // loading in background and notifyListeners() will refresh the UI.
  }

  runApp(LiveAssistantApp(settings: settings, historyStore: historyStore));
}

class LiveAssistantApp extends StatefulWidget {
  const LiveAssistantApp({
    super.key,
    required this.settings,
    this.historyStore,
  });

  final UserSettings settings;
  final ConversationHistoryStore? historyStore;

  @override
  State<LiveAssistantApp> createState() => _LiveAssistantAppState();
}

class _LiveAssistantAppState extends State<LiveAssistantApp> {
  late final AudioService _audio = AudioService();
  late final LiveSessionManager _manager = LiveSessionManager(
    settings: widget.settings,
    audio: _audio,
    historyStore: widget.historyStore,
  );

  @override
  void dispose() {
    _manager.dispose();
    _audio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        return MaterialApp(
          title: 'Live Assistant',
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: widget.settings.themeMode,
          debugShowCheckedModeBanner: false,
          // Adaptation mobile : on borne l'échelle de texte système (1.45x
          // max) pour que les grandes polices d'accessibilité n'éjectent
          // jamais l'orbe ni le dock hors de l'écran.
          builder: (context, child) {
            final brightness = Theme.of(context).brightness;
            final isDark = brightness == Brightness.dark;
            final overlay = isDark
                ? SystemUiOverlayStyle.light.copyWith(
                    statusBarColor: Colors.transparent,
                    systemNavigationBarColor: const Color(0xFF090A0C),
                    systemNavigationBarIconBrightness: Brightness.light,
                    statusBarIconBrightness: Brightness.light,
                  )
                : SystemUiOverlayStyle.dark.copyWith(
                    statusBarColor: Colors.transparent,
                    systemNavigationBarColor: const Color(0xFFF6F5F1),
                    systemNavigationBarIconBrightness: Brightness.dark,
                    statusBarIconBrightness: Brightness.dark,
                  );
            final clamped = TextScaler.linear(
              MediaQuery.textScalerOf(context).scale(100).clamp(85.0, 145.0) /
                  100.0,
            );
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: overlay,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: clamped),
                child: child!,
              ),
            );
          },
          home: HomeScreen(manager: _manager, settings: widget.settings),
          routes: {
            // Named route kept for deep-testing convenience.
            'settings': (_) =>
                SettingsScreen(settings: widget.settings, manager: _manager),
          },
        );
      },
    );
  }
}

// Re-exported for widget tests that need a fresh manager per test.
LiveSessionManager createManagerForTest({
  required UserSettings settings,
  required LiveAudioService audio,
}) => LiveSessionManager(settings: settings, audio: audio);
