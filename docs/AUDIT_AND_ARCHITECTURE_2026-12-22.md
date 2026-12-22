# Rapport d'audit technique et d'architecture — Live Assistant

**Date de vérification** : 22 décembre 2026  
**Dépôt cible** : `dialloabdoulghadirou1958-eng/live-assistant`  
**Mode** : Audit direct du code source présent dans l'espace de travail, vérifications documentaires et corrections ciblées.

> **Transparence environnementale** : ce conteneur ne dispose **ni** des binaires `flutter`/`dart` (donc pas de `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, ni build APK/Web exécutés ici), **ni** de `.git` / `gh` CLI (pas de création de branche ni de `git push` direct depuis ce terminal), **ni** d'appareil Android physique. Toutes les vérifications de signatures Dart/packages ont été réalisées directement sur les sources résolues dans `.pub-cache` et via les documentations officielles en ligne.

---

## 1. Documentations officielles et versions vérifiées (2026-12-22)

### Références consultées
- **Google Gemini Live API** : <https://ai.google.dev/gemini-api/docs/live>
- **Live Interactions API & WebRTC** : documentation officielle Gemini Live Interactions API (surfaces `/v1beta/interactions/{id}:webrtc` et `/v1beta/interactions/live`)
- **Flutter** : <https://docs.flutter.dev/> & <https://api.flutter.dev/>
- **Dart** : <https://dart.dev/>
- **WebRTC** : <https://webrtc.org/> · <https://www.w3.org/TR/webrtc/> · <https://datatracker.ietf.org/doc/html/rfc8834>
- **Package `gemini_live`** : <https://github.com/JAICHANGPARK/flutter_gemini_live> (sources locales inspectées dans `.pub-cache`)

### Versions résolues dans `pubspec.lock` et audit de compatibilité

| Dépendance | Version résolue | État / Notes vérifiées (2026-12-22) |
|---|---|---|
| `gemini_live` | `2026.12.20` | Implémente `BidiGenerateContent` (WebSocket). **N'implémente pas** `InteractionWebRTCTransport`. `IOWebSocketChannel` n'active pas explicitement `CompressionOptions`. |
| `flutter_soloud` | `5.6.1` | Build hooks C++ (NDK Android, Chrome Web, MSVC Build Tools requis sur Windows). Défaut `setBufferStream`: `bufferingTimeNeeds = 2.0 s`, buffer `100 MB`. |
| `record` | `7.2.0` (`record_android 2.3.0`, `record_web 2.2.1`, `record_platform_interface 2.2.0`) | Supporte `AudioRouteChangeMode.follow`, `AndroidAudioSource.voiceCommunication`, `AudioManagerMode.modeInCommunication`, `manageBluetooth`, et `hasPermission({bool request = true})`. |
| `flutter_secure_storage` | `11.2.0` (`flutter_secure_storage_web 2.1.1`) | RSA OAEP + AES-GCM (sans l'ancien `EncryptedSharedPreferences` déprécié). |
| `material_ui` | `1.14.0` | Package standalone recommandé pour Flutter 3.50+. |
| `http` | `1.7.0` | Utilisé uniquement par `GeminiKeyValidator` avec en-tête `x-goog-api-key`. |
| `flutter_lints` | `6.0.0` | Règles d'analyse statique. |
| `web_socket` / `web_socket_channel` | `1.0.1` / `3.0.3` | Transitives via `gemini_live`. |
| `flutter_webrtc` *(non installée)* | ~`1.6.3` (réf. publique) | Compatible Dart `>=3.3.0 <4.0.0`. Non ajoutée car inutile sans backend pour le flux WebRTC Gemini Live Interactions. |

### Modèles Gemini Live vérifiés
- **`gemini-4-live`** *(par défaut)* : supporté sur `BidiGenerateContent`, contexte 131 072 / sortie 65 536, `GoAway` (~60 s avant coupure, plafond ~60 min), `SessionResumptionConfig`, `ContextWindowCompressionConfig`, VAD automatique/manuel, `send_context_update`.
- **`gemini-live-1`** : modèle secondaire rapide.
- **`gemini-3.8-live-extended-thinking`** : **corrigé** — l'ancien identifiant `gemini-live-3.8-thinking` n'existait ni dans `LiveModels` de `gemini_live 2026.12.20` ni dans la documentation officielle. Une migration automatique est appliquée au chargement dans `UserSettings.load()`.

> **Non confirmé** : la compatibilité directe de `gemini-4-live` sur WebRTC sans backend émetteur de jetons n'a **pas** pu être confirmée. La tarification/quota exacts par compte dépendent du palier Google AI Studio (Free tier plafonné à ~5 sessions simultanées ; paliers payants 1–3 : 100 à 1 000 sessions selon la doc publique au moment de la vérification).

---

## 2. Évaluation architecturale : WebRTC vs WebSocket

| Critère | WebSocket (`BidiGenerateContent`) | WebRTC (`Live Interactions` / RFC 8834) |
|---|---|---|
| Transport | TCP + TLS (orienté flux ordonné) | UDP + DTLS/SRTP (temps réel) |
| Perte de paquets | Blocage TCP *head-of-line* (latence/coupures) | Pas de HoL blocking ; FEC/PLC intégrés à Opus |
| Codec / bande passante | PCM 16 kHz / 24 kHz brut (~256 / 384 kbps non compressé) | Opus adaptatif (avec pertes, ~16–48 kbps selon profil) |
| Jitter buffer | Géré côté app (SoLoud, ajusté à 120 ms) | Géré nativement par WebRTC (NetEQ adaptatif) |
| Compression transport | Non négociée explicitement dans `gemini_live` | Compression audio native Opus *(avec pertes)* |
| Compatibilité modèle | `gemini-4-live`, `gemini-live-1`, `gemini-3.8-live-extended-thinking` | `gemini-live-1`, `gemini-live-duplex-1` (parité `gemini-4-live` non confirmée) |
| Backend requis | **Non** (clé locale possible pour usage strictement personnel) | **Oui** (création d'interaction + jeton `/v1beta/interactions/{id}/auth_tokens`) |
| Support `gemini_live 2026.12.20` | Natif | Absent |
| Complexité / maintenance | Faible | Élevée (SDP, ICE, STUN/TURN, cycle natif, backend) |

### Décision retenue
- **Conserver WebSocket (`BidiGenerateContent`)** comme transport de production actuel afin de respecter la contrainte produit (**aucun backend personnel**) et la réalité des API stables supportées par `gemini_live 2026.12.20`.
- **Ne pas mélanger** `BidiGenerateContent` et Live Interactions API, et **ne pas simuler** un transport WebRTC inexistant.
- **Ne pas prétendre** que `permessage-deflate` est actif : la source `web_socket_service_io.dart` n'ajoute aucune `CompressionOptions`.

### Architecture minimale pour une future migration WebRTC + secours WebSocket
Si le projet évolue vers un déploiement multi-utilisateurs ou un réseau mobile très dégradé :
1. **Backend minimal stateless** (Cloud Run / Edge Function) :
   - Authentifie l'utilisateur (ex. Firebase Auth / OIDC).
   - Appelle l'API Google avec la clé serveur (jamais envoyée au client) pour créer la session/interaction et délivrer un **jeton éphémère à durée courte**.
   - Expose une route `POST /api/live/token` (et optionnellement `POST /api/live/interaction`).
2. **Client Flutter** :
   - Transport principal : `flutter_webrtc` + endpoint Live Interactions `:webrtc` (Opus natif, `DataChannel` pour événements).
   - Transport secondaire (secours réel uniquement après échec ICE/SDP détecté) : WebSocket (`BidiGenerateContent` ou Live Interactions WS selon l'API retenue).
   - **Important** : l'API ne garantit pas le transfert *sans perte* d'une session active entre WebRTC et WebSocket ; un basculement exige l'arrêt propre de l'ancien transport, la création d'une nouvelle session (sans doublons) et la ré-injection éventuelle du contexte textuel conservé côté client.

---

## 3. Défauts identifiés et corrections implémentées

### Critiques (corrigés)
1. **Reconnexion automatique et reprise de session désactivées** *(contrairement au README précédent)*
   - `LiveSessionManager` ne passait aucun `reconnectPolicy` à `GeminiLiveSessionController` (`null` désactivait reconnexion sur fermeture anormale, `GoAway` et réutilisation de handle).
   - `buildLiveConnectParameters` n'activait ni `SessionResumptionConfig()` ni `ContextWindowCompressionConfig`.
   - **Correction** : création de `lib/services/reconnect_policy.dart` (`JitteredReconnectPolicy`, ±25 %, 5 tentatives max, 500 ms–12 s), activation de `SessionResumptionConfig()` et `ContextWindowCompressionConfig(slidingWindow: SlidingWindow())`, garde sur `controller.isReconnecting` dans `onClose`/`onError`, détection de l'épuisement des tentatives, bannière `_ReconnectBanner` dans `HomeScreen`.
2. **Conditions de concurrence `start()` / `stop()` / changement de clé**
   - Aucun jeton de génération dans `start()` : un `stop()` pendant `ensureMicPermission()` ou `controller.connect()` pouvait laisser le micro redémarrer sur une session arrêtée.
   - `_teardownClient()` n'annulait pas `_incomingAudioSub`.
   - `HomeScreen` n'écoutait pas `AppLifecycleState.detached`.
   - **Correction** : `_sessionGeneration`, `_isStarting`, `_isStopping`, vérification de génération après chaque `await` et dans les callbacks audio/WebSocket, annulation de `_incomingAudioSub` dans `_teardownClient()`, gestion de `AppLifecycleState.detached`.
3. **Latence audio initiale de 2,0 s et mémoire non bornée (100 Mo)**
   - `SoLoud.instance.setBufferStream` omettait `bufferingTimeNeeds` (2,0 s par défaut) et `maxBufferSizeDuration` (100 Mo par défaut).
   - `flushPlayback()` exécutait `resetBufferStream()` hors de `_playChain` (course avec `addAudioDataStream`).
   - `_outputAmplitude` était mis à jour avant l'exécution dans `_playChain` ; aucun `SoundHandle` n'était conservé (`getActiveVoiceCount() == 0` global).
   - `startMic()` n'avait pas de callback `onDone` ; `stopMic()` arrêtait le recorder avant d'annuler `_micSub`.
   - **Correction** : `bufferingTimeNeeds: 0.12`, `maxBufferSizeDuration: Duration(seconds: 30)`, suivi de `SoundHandle` + `getIsValidVoiceHandle`, sérialisation `_enqueuePlayback` (chunk, flush, stop, dispose), annulation `_micSub` avant `_recorder?.stop()`, `onDone`, `AudioRouteChangeMode.follow`, `AndroidAudioSource.voiceCommunication`, `AudioManagerMode.modeInCommunication`, `manageBluetooth: true`, `autoGain: true`, évitement du double prompt permission (`hasPermission(request: !_permissionConfirmed)`).
4. **Identifiant modèle non confirmé**
   - `gemini-live-3.8-thinking` remplacé par `gemini-3.8-live-extended-thinking` (avec migration automatique au chargement).
5. **Configuration iOS cassante**
   - `NSMicrophoneUsageDescription` manquant dans `ios/Runner/Info.plist` (crash garanti au premier accès micro sur iOS). `CFBundleDisplayName` encore à `"Jumia"`.
   - **Correction** : ajout de `NSMicrophoneUsageDescription` et renommage `CFBundleDisplayName` en `Live Assistant`.

### Moyens / Performance / Observabilité (corrigés)
6. **Surcharge CPU/GPU de l'interface pendant l'audio**
   - `atmosphere.dart` : 520 `drawCircle` individuels pour le grain chaque frame → remplacé par 1 seul `canvas.drawRawPoints(PointMode.points, ...)` mis en cache par `Size` (`Float32List`, 420 points) et réutilisation des `Paint`.
   - `voice_orb.dart` : réutilisation des `Paint` dans les boucles des graduations et des 56 barres radiales (~108 allocations évitées par frame).
   - `mic_key.dart` : arrêt du ticker `_pulse.repeat()` quand l'app est au repos, et réutilisation de `tickPaint`.
7. **Permissions Android audio / Bluetooth / réseau**
   - Ajout de `MODIFY_AUDIO_SETTINGS`, `ACCESS_NETWORK_STATE` et `BLUETOOTH_CONNECT` dans `AndroidManifest.xml`.
8. **Diagnostic technique non sensible**
   - Ajout d'une section « Diagnostic de session » dans `SettingsScreen` (uniquement si `manager != null`, rétrocompatible avec les tests widgets existants) exposant : transport, état, disponibilité du handle de reprise, temps de connexion, TTFA, reconnexions, échecs et score de stabilité. Aucune clé API, URL ni transcription n'est affichée ou journalisée.
9. **Mise à jour à chaud de l'instruction système**
   - Propagation via `controller.sendContextUpdate(systemInstruction: ...)` lorsque la session est connectée.

### Points non modifiés volontairement (dettes connues documentées)
- `pubspec.yaml` conserve `name: jumia` pour éviter un refactoring massif des imports `package:jumia/...` non demandé.
- `android/app/build.gradle.kts` conserve `applicationId = "com.jumia.jumia"` et la signature debug en release (à configurer avec un keystore dédié avant publication sur store).
- `ios/Runner/Info.plist` conserve `CFBundleName = jumia` (lié au nom du binaire Xcode).
- **Web** : la clé API reste transmise en query param (`?key=...`) car l'API `WebSocket` des navigateurs ne permet pas d'en-têtes HTTP personnalisés.

---

## 4. Audit de sécurité

| Point vérifié | État | Détail |
|---|---|---|
| Stockage clé API | Bon | `flutter_secure_storage 11.2.0` uniquement (jamais `SharedPreferences`, jamais en dur). |
| Validateur clé | Bon | En-tête `x-goog-api-key`, timeout 15 s, pas d'interpolation d'erreur brute. |
| Logs / erreurs runtime | Bon | `LiveSessionManager` ne journalise que `e.runtimeType` et le `code` de fermeture. |
| Transport WebSocket IO | Bon | En-têtes HTTP supportés (`supportsHeaders = true`). |
| Transport WebSocket Web | Risque inhérent | Navigateur sans en-têtes WS → `?key=...` en URL. **Acceptable uniquement pour usage personnel local**, pas en production publique. |
| Changement / suppression clé | Bon | Annulation génération + `stop()` + `_teardownClient()` (y compris `_incomingAudioSub`) + rebuild immédiat. |
| Champs de saisie clé | Bon | `obscureText`, `autofillHints: null`, `autocorrect: false`, `enableSuggestions: false`. |

---

## 5. Statut des vérifications

- **Vérifié dans les documentations et sources `.pub-cache`** : oui (voir §1).
- **Implémenté dans le code** : oui (voir §3).
- **Tests ajoutés** : `JitteredReconnectPolicy`, race `stop()` pendant `start()`, présence de `sessionResumption` & `contextWindowCompression`, migration `gemini-live-3.8-thinking` → `gemini-3.8-live-extended-thinking`.
- **Non exécutable dans ce conteneur** : `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, `flutter build apk --release`, `flutter build web --release`, tests matériels Android/Bluetooth/écho, et `git checkout -b` / `git push` (absences de SDK Flutter/Dart et de `.git`/`gh`).
