# Plan d'implémentation — Backend local embarqué + Gemini Live WebRTC

**Date** : 22 décembre 2026  
**Dépôt cible** : `dialloabdoulghadirou1958-eng/live-assistant`  
**Branche cible** : branche dédiée (non créée dans ce conteneur car `.git` est absent de l'espace de travail — à créer lors de l'import GitHub).

---

## 1. État initial (Phase 1 — Audit complet)

### Environnement détecté
| Composant | Valeur réelle vérifiée |
|---|---|
| Flutter | `3.50.4` (channel `stable`, revision `fd84ba6db8`) |
| Dart | `3.14.4` (`pubspec.yaml`: `sdk: ^3.14.0`) |
| Android Gradle Plugin | `9.3.1` (`android/settings.gradle.kts`) |
| Kotlin Android Plugin | `2.4.20` (`android/settings.gradle.kts`) |
| Gradle Wrapper | `9.5.0` (`gradle-9.5.0-all.zip`) |
| `compileSdk` / `minSdk` / `targetSdk` | délégués à Flutter (`flutter.*`, Java 17) |
| `applicationId` / `namespace` | `com.jumia.jumia` (dette connue conservée) |
| Permissions Android | `INTERNET`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `ACCESS_NETWORK_STATE`, `BLUETOOTH_CONNECT` |
| Dépôt `.git` | **Absent** dans ce conteneur |
| SDK Android / `adb` / `java` / émulateur | **Absents** dans ce conteneur |
| Compilateur C Linux `clang` | **Absent** (`gcc` présent, `flutter_soloud` v5 exige `clang` pour ses tests natifs Linux) |

### Packages existants (`pubspec.yaml`)
- `material_ui: ^1.1.0` (résolu `1.14.0`)
- `http: ^1.2.0` (résolu `1.7.0`)
- `gemini_live: ^2026.12.2` (résolu `2026.12.20` — implémente uniquement WebSocket `BidiGenerateContent`, **pas** `InteractionWebRTCTransport`)
- `record: ^7.2.0` (capture micro PCM 16 kHz / AEC / NS / AGC / Bluetooth)
- `flutter_soloud: ^5.5.2` (lecture PCM 24 kHz continue, pré-tampon 120 ms, plafond 30 s)
- `flutter_secure_storage: ^11.2.0` (stockage local chiffré)
- `flutter_lints: ^6.0.0` (dev)

### Architecture actuelle
- `lib/main.dart` : racine `LiveAssistantApp`, orientation portrait, thèmes Diapason clair/sombre.
- `lib/app/` : `theme.dart`, `atmosphere.dart`, `motion.dart` (refonte visuelle Diapason déjà en place, **ne pas modifier**).
- `lib/models/transcript_entry.dart` : `TranscriptRole`, `TranscriptEntry`, `LiveSessionUiState`.
- `lib/services/` :
  - `secure_store.dart` (`SecureStore`, `FlutterSecureStore`)
  - `user_settings.dart` (clé API, voix, langue, modèle, thème, instruction système, `GeminiKeyValidator`)
  - `reconnect_policy.dart` (`JitteredReconnectPolicy`, backoff exponentiel ±25 %, 5 tentatives max)
  - `live_audio_service.dart` (contrat pur Dart + `pcmAmplitude`)
  - `audio_service.dart` (`record` + `flutter_soloud` sérialisé par `_playChain` et `_playbackEpoch`)
  - `live_connect_config.dart` (`buildLiveConnectParameters` avec reprise + compression contexte)
  - `live_session_manager.dart` (cycle de vie WebSocket, jeton de génération `_sessionGeneration`, barge-in front montant, reconnexion, métriques)
- `lib/screens/` : `api_key_setup_screen.dart`, `home_screen.dart`, `settings_screen.dart`.
- `lib/widgets/` : `brand_mark.dart`, `voice_orb.dart`, `mic_key.dart`, `status_line.dart`, `studio_button.dart`, `gradient_button.dart`, `transcript_entry.dart`, `transcript_sheet.dart`.

### Protections existantes à préserver impérativement
1. Garde anti-concurrence `_sessionGeneration`, `_isStarting`, `_isStopping` entre `start()`, `stop()` et changement de clé API.
2. Arrêt propre sur `AppLifecycleState.paused` et `detached` (`suspendForBackground()`).
3. Absence totale de clé API, d'URL complète ou de jeton dans les logs (`debugPrint` typé uniquement).
4. Barge-in front montant (une seule purge par interruption).
5. `JitteredReconnectPolicy` (backoff exponentiel + jitter ±25 %, plafond d'essais).
6. Rétrocompatibilité des tests existants (`test/live_session_manager_test.dart`, `test/user_settings_test.dart`, `test/widgets_test.dart`).

---

## 2. Comparaison : Service Dart en mémoire vs Serveur HTTP local embarqué

| Critère | Service Dart in-process (`LocalGeminiBackend`) | Serveur `HttpServer` loopback (`127.0.0.1:0`) |
|---|---|---|
| Surface d'attaque Android | **Minimale** (aucun port TCP ouvert, inaccessible aux autres apps locales) | Port local accessible à toute app partageant le réseau loopback |
| Temps de démarrage | **< 1 ms** (allocation mémoire simple) | ~5–30 ms (bind socket, sélection de port) |
| Cycle de vie / fuites | Déterministe (`start()` / `stop()` / `dispose()`) | Risque de socket orphelin en arrière-plan Android / Doze |
| Compatibilité multi-plateforme | **Android, iOS, Desktop et Web** | IO uniquement (`dart:io` indisponible sur Web) |
| Complexité / dépendances | Faible, zéro parsing HTTP interne inutile | Plus élevée (routage, validation HTTP, CORS, timeouts locaux) |
| Remplaçabilité par backend distant | **Identique** via l'interface `GeminiBackendClient` | Identique |

**Décision** : implémenter **`LocalGeminiBackend`** comme **service Dart in-process** implémentant l'interface abstraite **`GeminiBackendClient`**, accompagné d'un adaptateur prêt à l'emploi **`RemoteGeminiBackend`** (HTTPS vers un futur Cloud Run / Edge Function via `--dart-define=GEMINI_BACKEND_URL=...`).

---

## 3. Architecture cible (modules sous `lib/services/webrtc/`)

```text
Flutter UI (HomeScreen / SettingsScreen / Diagnostic panel)
   │
   ▼
LiveSessionManager (orchestration unifiée, garde _sessionGeneration)
   ├── [mode: WebRTC (Live Interactions v1beta)]
   │      └── GeminiWebRTCTransport
   │             ├── GeminiBackendClient (interface interchangeable)
   │             │      ├── LocalGeminiBackend (par défaut, en mémoire)
   │             │      │      ├── GeminiInteractionService (POST /v1beta/interactions, store: false)
   │             │      │      └── GeminiTokenService (POST /auth_tokens, DELETE révocation)
   │             │      └── RemoteGeminiBackend (HTTPS futur backend distant)
   │             ├── GeminiWebRtcEngine (interface testable)
   │             │      └── FlutterWebRtcEngine (flutter_webrtc 1.8.0 : RTCPeerConnection, RTP, DataChannel "events")
   │             ├── GeminiDiagnostics (état temps réel non sensible + latences)
   │             └── JitteredReconnectPolicy (backoff exponentiel + jitter ±25 %)
   └── [mode: WebSocket (BidiGenerateContent — secours explicite)]
          └── GeminiLiveSessionController (existant, inchangé)
```

### Fichiers à créer / modifier
- **Nouveaux fichiers** :
  - `lib/services/webrtc/gemini_connection_state.dart`
  - `lib/services/webrtc/gemini_diagnostics.dart`
  - `lib/services/webrtc/gemini_interaction_service.dart`
  - `lib/services/webrtc/gemini_token_service.dart`
  - `lib/services/webrtc/gemini_backend_client.dart`
  - `lib/services/webrtc/local_gemini_backend.dart`
  - `lib/services/webrtc/remote_gemini_backend.dart`
  - `lib/services/webrtc/gemini_webrtc_engine.dart`
  - `lib/services/webrtc/flutter_webrtc_engine.dart`
  - `lib/services/webrtc/gemini_webrtc_transport.dart`
  - `test/webrtc_backend_test.dart`
  - `test/webrtc_transport_test.dart`
  - `docs/WEBRTC_OFFICIAL_RESEARCH.md`
  - `docs/WEBRTC_SECURITY.md`
  - `docs/WEBRTC_TEST_REPORT.md`
- **Fichiers modifiés** :
  - `pubspec.yaml` (`flutter_webrtc: ^1.8.0`)
  - `lib/services/user_settings.dart` (`LiveTransportMode`, ajout `gemini-live-duplex-1`, clé de dev externe `--dart-define=GEMINI_DEV_API_KEY`, URL backend distant `--dart-define=GEMINI_BACKEND_URL`)
  - `lib/services/live_session_manager.dart` (intégration propre des deux transports sans masquage silencieux d'erreur, unification des transcriptions, exposition de `diagnostics` et `toggleSpeakerphone`)
  - `lib/screens/settings_screen.dart` (sélecteur de transport explicite + panneau de diagnostic technique complet non sensible)
  - `README.md` (guide de configuration, lancement, architecture WebRTC et limites connues)
