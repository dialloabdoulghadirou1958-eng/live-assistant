# Live Assistant

Application personnelle Flutter de conversation vocale temps réel avec
**Google Gemini Live** (`gemini-4-live` par défaut), directement depuis
l'appareil : **aucun backend personnel** (ni serveur, ni Firebase, ni Supabase,
ni proxy). Le téléphone dialogue directement avec l'endpoint officiel Google
WebSocket `BidiGenerateContent`.

## Fonctionnement

1. Au premier lancement, l'écran de configuration demande la clé API Gemini.
   Elle est validée par une vraie requête Google (`GET /v1beta/models`, en-tête
   `x-goog-api-key`, rejetée si Google ne répond pas HTTP 200), puis stockée
   uniquement dans `flutter_secure_storage`.
2. L'écran principal affiche au repos l'orbe « Éclat », l'état de session et le
   déclencheur micro. Pendant une session live, l'orbe reste seule à l'écran
   (les transcriptions sont conservées en arrière-plan par le contrôleur) et
   le composeur texte apparaît dans le dock inférieur.
3. Le micro capture du **PCM 16 bits / 16 kHz / mono** via `record`
   (`echoCancel`, `noiseSuppress`, `autoGain`, `AudioRouteChangeMode.follow`,
   et sur Android `AndroidAudioSource.voiceCommunication` +
   `AudioManagerMode.modeInCommunication` + `manageBluetooth: true`).
4. Gemini répond en **PCM 24 kHz / mono** lu via un flux continu SoLoud
   (`flutter_soloud`) réglé à **`bufferingTimeNeeds: 0.12` s** (au lieu du
   défaut de 2,0 s) et plafonné à **30 s de tampon** (au lieu de 100 Mo).
5. **Interruption (barge-in)** : l'événement `interrupted` incrémente
   synchronement l'époque de lecture et vide la file SoLoud (une seule fois par
   front montant). Les fragments audio encore en transit appartenant à la
   réponse annulée sont ignorés.
6. **Reconnexion & reprise de session** : `LiveSessionManager` active
   `JitteredReconnectPolicy` (backoff exponentiel avec jitter symétrique ±25 %,
   5 tentatives max de 500 ms à 12 s), `SessionResumptionConfig()` et
   `ContextWindowCompressionConfig(slidingWindow: SlidingWindow())`, y compris
   sur avis serveur `GoAway`. Une bannière discrète signale la reprise en
   cours ; si les tentatives échouent, l'état passe proprement en erreur avec
   arrêt audio.
7. **Cycle de vie mobile** : sur `AppLifecycleState.paused` et `detached`, la
   session, le micro et la lecture sont arrêtés proprement (un jeton de
   génération empêche toute course entre `start()` et `stop()`).

## Transport : WebSocket vs WebRTC

Voir l'audit complet dans
[`docs/AUDIT_AND_ARCHITECTURE_2026-12-22.md`](docs/AUDIT_AND_ARCHITECTURE_2026-12-22.md).

- **WebSocket (`BidiGenerateContent`)** est conservé comme transport principal
  car l'application fonctionne **sans backend personnel** et le package
  `gemini_live 2026.12.20` n'implémente pas `InteractionWebRTCTransport`.
- **WebRTC (Live Interactions API)** offre de meilleures performances sur
  réseaux mobiles instables (UDP, Opus avec FEC/PLC, absence de blocage
  TCP head-of-line), mais exige un backend minimal pour créer l'interaction et
  délivrer des jetons éphémères scopés (`/v1beta/interactions/{id}/auth_tokens`).
  Les deux protocoles ne sont volontairement **pas** mélangés.
- Aucune compression WebSocket (`permessage-deflate`) n'est explicitement
  négociée ou revendiquée par `gemini_live` (`IOWebSocketChannel.connect` sans
  `CompressionOptions`).

## Paramètres & Diagnostic

- **Clé API** : saisie masquée/visible, test réel Google, modification,
  suppression confirmée.
- **Voix** : 8 voix prédéfinies (`Puck`, `Charon`, `Kore`, `Fenrir`, `Aoede`,
  `Leda`, `Orus`, `Zephyr`).
- **Langue** : `speech_config.language_code` (français `fr-FR` par défaut).
- **Modèles Gemini Live sélectionnables** :
  - `gemini-4-live` (par défaut — conversation temps réel),
  - `gemini-live-1` (secondaire — réactivité maximale),
  - `gemini-3.8-live-extended-thinking` (secondaire — raisonnement approfondi ;
    migration automatique de l'ancien identifiant `gemini-live-3.8-thinking`).
- **Instruction système** personnalisable (propagée à chaud via
  `sendContextUpdate` lorsqu'une session est connectée).
- **Thème** clair / sombre / système.
- **Diagnostic de session** (non sensible) : transport, état, disponibilité du
  handle de reprise, temps de connexion, premier audio (TTFA), reconnexions,
  échecs et score de stabilité. Aucune clé API, URL ni conversation n'est
  journalisée.

## Sécurité de la clé

- La clé est stockée uniquement via `flutter_secure_storage` (`11.2.0`) — jamais
  en dur, jamais dans `SharedPreferences`, jamais dans les logs (les erreurs
  brutes susceptibles de contenir l'URL ne sont pas affichées/interpolées).
- `GeminiKeyValidator` envoie la clé via l'en-tête HTTP `x-goog-api-key`.
- **IO vs Web** : sur mobile/desktop (`dart:io`), `gemini_live` envoie les
  en-têtes sur le handshake WebSocket. Sur navigateur Web, l'API standard
  `WebSocket` interdit les en-têtes personnalisés : la clé transite donc en
  paramètre d'URL (`?key=...`).
- Pour un déploiement multi-utilisateurs / production publique, un backend
  minimal émettant des jetons éphémères est indispensable (architecture décrite
  dans `docs/AUDIT_AND_ARCHITECTURE_2026-12-22.md`).

## Permissions plateformes

- **Android** (`android/app/src/main/AndroidManifest.xml`) : `INTERNET`,
  `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `ACCESS_NETWORK_STATE`,
  `BLUETOOTH_CONNECT` (API 31+).
- **iOS** (`ios/Runner/Info.plist`) : `NSMicrophoneUsageDescription` ajouté et
  `CFBundleDisplayName` aligné sur `Live Assistant`.

## Développement & Vérification

```bash
flutter pub get
dart format .
flutter analyze
flutter test
flutter build apk --release
flutter build web --release
```

> **Note environnement** : l'audit du 2026-12-22 a été réalisé dans un
> conteneur sans SDK `flutter`/`dart` ni dépôt `.git` local ; les commandes
> ci-dessus doivent être exécutées sur un poste équipé de Flutter 3.50+ /
> Dart 3.14+ (avec Visual Studio Build Tools C++ sous Windows pour le hook
> natif `flutter_soloud` v5).

## Architecture

```text
lib/
  main.dart                     composition racine, thème, routage par présence de clé
  app/                          thème Éclat, fond auroral (grain mis en cache), mouvement
  models/transcript_entry.dart  états d'UI de la session
  services/
    secure_store.dart           abstraction du stockage sécurisé (flutter_secure_storage)
    user_settings.dart          préférences, migration modèle, validateur réel de clé API
    reconnect_policy.dart       backoff exponentiel avec jitter borné (±25 %)
    live_audio_service.dart     contrat audio pur Dart (testable) + RMS PCM
    audio_service.dart          record (micro AEC/Bluetooth) + flutter_soloud (120 ms)
    live_connect_config.dart    setup BidiGenerateContent + reprise + compression contexte
    live_session_manager.dart   cycle de vie, jeton de génération, reconnexion, métriques
  screens/                      configuration initiale, accueil, paramètres & diagnostic
  widgets/                      brand_mark, voice_orb, mic_key, status_line,
                                transcript_entry, gradient_button
docs/
  AUDIT_AND_ARCHITECTURE_2026-12-22.md  rapport d'audit complet
test/                           tests unitaires et widgets
```

## Limites connues

- Le nom de package Dart dans `pubspec.yaml` reste `jumia` (héritage du modèle
  initial) afin d'éviter un renommage massif non demandé des imports.
- `android/app/build.gradle.kts` conserve `applicationId = "com.jumia.jumia"`
  et la signature debug pour la build release (à remplacer avant publication).
- Les performances réelles d'annulation d'écho, de routage Bluetooth et la
  latence bout-en-bout doivent être validées sur un appareil Android physique
  avec une vraie clé API Gemini.
