# Live Assistant

Application Flutter de conversation vocale temps réel avec **Google Gemini Live**, dotée du système de design **Diapason** et de **deux transports sélectionnables** :

- **WebSocket (`BidiGenerateContent`)** — transport par défaut (`gemini-4-live`), direct depuis l'appareil sans backend.
- **WebRTC (`Live Interactions API v1beta`)** — transport vocal natif (`flutter_webrtc`, RTP Opus + `RTCDataChannel "events"`), alimenté par un **backend local embarqué en mémoire** (`LocalGeminiBackend`) ou un **backend distant HTTPS** (`RemoteGeminiBackend`).

---

## Fonctionnement

1. **Clé API** : saisie au premier lancement dans l'écran de configuration, validée par une vraie requête Google (`GET /v1beta/models` via l'en-tête `x-goog-api-key`) et stockée uniquement dans `flutter_secure_storage`. Pour le développement local ou le mode serveur distant, des `--dart-define` optionnels sont supportés (voir plus bas).
2. **Interface « Diapason »** : écran d'accueil centré autour de l'orbe vocale, dock inférieur (micro, composeur texte, transcription à la demande), écran de paramètres et diagnostic complet en temps réel.
3. **Mode WebRTC (`v1beta`)** :
   - `LocalGeminiBackend` (in-process, **aucun port TCP ouvert** sur Android) crée l'interaction avec `store: false` (`POST /v1beta/interactions`), génère un **jeton éphémère scopé** (`POST /v1beta/interactions/{id}/auth_tokens`) et ne transmet que ce jeton au transport WebRTC.
   - `FlutterWebRtcEngine` (`flutter_webrtc 1.8.0`) crée la `RTCPeerConnection` (STUN Google), capture le micro avec AEC/NS/AGC, ouvre un `RTCDataChannel` ordonné nommé `"events"`, génère l'offre SDP et attend de façon bornée les candidats ICE.
   - Échange SDP via `POST /v1beta/interactions/{id}:webrtc?auth_token=...` (`Content-Type: application/sdp`).
   - Reconnexion bornée avec jitter (`JitteredReconnectPolicy`), renouvellement de jeton (ou nouvelle interaction si `store: false` l'impose), révocation `DELETE` en best-effort et fermeture déterministe de toutes les ressources.
   - **Aucun fallback silencieux** vers WebSocket : en cas d'erreur WebRTC, l'erreur est clairement affichée à l'utilisateur.
   - Le contrôle haut-parleur (`Helper.setSpeakerphoneOn`) est exposé sur mobile (inactif sur Web).
4. **Mode WebSocket (`BidiGenerateContent`)** :
   - Micro **PCM 16 bits / 16 kHz / mono** via `record` (`echoCancel`, `noiseSuppress`, `autoGain`, `manageBluetooth: true` sur Android).
   - Lecture **PCM 24 kHz / mono** via `flutter_soloud` (`bufferingTimeNeeds: 0.12 s`, plafond 30 s).
   - Interruption immédiate (barge-in), reprise de session (`SessionResumptionConfig`), compression de fenêtre de contexte (`ContextWindowCompressionConfig`) et gestion `GoAway`.
5. **Cycle de vie mobile** : arrêt propre de la session, du micro, du haut-parleur et des ressources WebRTC sur `AppLifecycleState.paused` et `detached` (protégé contre les courses `start()`/`stop()`).

---

## Modèles Gemini Live disponibles

- `gemini-4-live` — modèle WebSocket par défaut.
- `gemini-live-1` — recommandé pour WebRTC (GA, tours de parole + texte en cours de session).
- `gemini-live-duplex-1` — full-duplex `v1beta` (WebRTC, les envois texte discrets en cours de session sont refusés proprement).
- `gemini-3.8-live-extended-thinking` — raisonnement approfondi (WebSocket).

---

## Paramètres & Diagnostic (non sensible)

Dans **Paramètres** :
- **Transport** : bascule explicite **WebRTC (v1beta)** / **WebSocket** (arrête proprement toute session active).
- **Clé API**, **Voix** (8 voix prédéfinies), **Langue** (`fr-FR` par défaut), **Modèle**, **Instruction système** et **Thème** (clair / sombre / système).
- **Diagnostic de session** : affiche l'état du backend embarqué/distant, l'état de l'interaction, le statut et la durée restante du jeton éphémère (jamais sa valeur), les états WebRTC / ICE / DataChannel `"events"` / micro / audio distant, la durée, les latences (connexion, SDP, premier audio TTFA), les reconnexions et la dernière erreur **assainie**.

---

## Configuration optionnelle par `--dart-define`

```bash
# Développement local uniquement (ne jamais publier un APK avec cette option)
flutter run --dart-define=GEMINI_DEV_API_KEY="VOTRE_CLE_DEV"

# Production / multi-utilisateurs avec backend distant HTTPS
flutter run --dart-define=GEMINI_BACKEND_URL="https://votre-backend.example.com"
```

> **Avertissement de sécurité** : un backend local embarqué dans l'APK n'est **pas** une frontière de sécurité (une clé stockée ou injectée sur l'appareil peut être extraite sur un appareil compromis). Pour toute distribution publique, utilisez `RemoteGeminiBackend` via `GEMINI_BACKEND_URL`. Détails complets dans [`docs/WEBRTC_SECURITY.md`](docs/WEBRTC_SECURITY.md).

---

## Permissions plateformes

- **Android** (`android/app/src/main/AndroidManifest.xml`) : `INTERNET`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `ACCESS_NETWORK_STATE`, `BLUETOOTH_CONNECT` (API 31+).
- **iOS** (`ios/Runner/Info.plist`) : `NSMicrophoneUsageDescription`, `CFBundleDisplayName` = `Live Assistant`.

---

## Développement & Vérification

```bash
flutter pub get
dart format .
flutter analyze
flutter test
flutter build apk --release
flutter build web --release --no-wasm-dry-run
```

Pour l'aperçu Web embarqué (AI Studio) :

```bash
node serve-flutter.mjs --port 3000 --host 0.0.0.0
```

---

## Documentation technique

- [`docs/WEBRTC_IMPLEMENTATION_PLAN.md`](docs/WEBRTC_IMPLEMENTATION_PLAN.md) — audit et architecture backend embarqué + WebRTC.
- [`docs/WEBRTC_OFFICIAL_RESEARCH.md`](docs/WEBRTC_OFFICIAL_RESEARCH.md) — recherche API Live Interactions `v1beta`, modèles et `flutter_webrtc`.
- [`docs/WEBRTC_SECURITY.md`](docs/WEBRTC_SECURITY.md) — modèle de menaces, assainissement des logs et migration `RemoteGeminiBackend`.
- [`docs/WEBRTC_TEST_REPORT.md`](docs/WEBRTC_TEST_REPORT.md) — résultats réels des tests, analyses et limites de l'environnement.
- [`docs/DESIGN_RESEARCH_2026-12-22.md`](docs/DESIGN_RESEARCH_2026-12-22.md) & [`docs/DESIGN_SYSTEM.md`](docs/DESIGN_SYSTEM.md) — recherche et système de design Diapason.
- [`docs/AUDIT_AND_ARCHITECTURE_2026-12-22.md`](docs/AUDIT_AND_ARCHITECTURE_2026-12-22.md) — audit initial de l'architecture WebSocket.

---

## Architecture

```text
lib/
  main.dart                     composition racine, thème, routage par présence de clé
  app/                          système de design Diapason (thème, atmosphère, mouvement)
  models/transcript_entry.dart  états d'UI et entrées de transcription
  services/
    secure_store.dart           stockage sécurisé (flutter_secure_storage)
    user_settings.dart          préférences, transport, modèles, --dart-define, validateur
    reconnect_policy.dart       backoff exponentiel avec jitter borné (±25 %)
    live_audio_service.dart     contrat audio pur Dart + RMS PCM
    audio_service.dart          record (micro AEC/BT) + flutter_soloud (120 ms)
    live_connect_config.dart    setup WebSocket BidiGenerateContent
    live_session_manager.dart   orchestration unifiée WebRTC / WebSocket & métriques
    webrtc/
      gemini_connection_state.dart   états, modèles et assainissement (redact)
      gemini_diagnostics.dart        journal borné non sensible
      gemini_interaction_service.dart création d'interaction v1beta (store: false)
      gemini_token_service.dart      émission / révocation des auth_tokens éphémères
      gemini_backend_client.dart     interface backend interchangeable
      local_gemini_backend.dart      backend local embarqué in-process
      remote_gemini_backend.dart     adaptateur HTTPS pour backend distant
      gemini_webrtc_engine.dart      contrat moteur WebRTC testable
      flutter_webrtc_engine.dart     moteur natif flutter_webrtc 1.8.0
      gemini_webrtc_transport.dart   signalisation SDP, DataChannel "events", reconnexion
  screens/                      configuration initiale, accueil, paramètres & diagnostic
  widgets/                      composants Diapason (orbe, boutons, modales, transcription)
test/                           tests unitaires, widgets, backend et transport WebRTC
```

---

## Limites connues

- Le nom de package Dart dans `pubspec.yaml` reste `jumia` (héritage initial) afin d'éviter un renommage massif non demandé des imports.
- `android/app/build.gradle.kts` conserve `applicationId = "com.jumia.jumia"` et la signature debug pour la build release (à remplacer avant publication).
- Les tests matériels Android (micro, haut-parleur, Bluetooth, AEC, compilation APK) et un appel Gemini Live WebRTC réel avec une clé API active doivent être exécutés sur un poste/appareil équipé du SDK Android et d'une clé valide.

