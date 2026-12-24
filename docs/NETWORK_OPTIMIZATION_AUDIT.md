# Audit technique — Consommation réseau (Live Assistant)

Date : 2026-12-24  
Application : **Live Assistant** (`pubspec.yaml` : `jumia`, Flutter `3.50.4`, Dart `3.14.4`)  
Transports audités : **WebSocket** (`gemini_live: 2026.12.20`, `BidiGenerateContent`) et **WebRTC** (`flutter_webrtc: 1.8.0`, Gemini Live Interactions API `v1beta`)

---

## 1. Cartographie du code inspecté

| Domaine | Fichiers clés | Rôle |
| --- | --- | --- |
| Orchestration session | `lib/services/live_session_manager.dart` | Cycle de vie WS/WebRTC, flux micro, barge-in, reconnexion, paramètres |
| Configuration WS | `lib/services/live_connect_config.dart` | `sessionResumption`, `contextWindowCompression`, paramètres `BidiGenerateContent` |
| Protection écho web | `lib/services/audio_echo_guard.dart` | Contournement Chrome Android haut-parleur (`echoCancellation: false`) |
| Mesure bande passante | `lib/services/bandwidth_meter.dart` | Estimation WS (Base64/JSON/WS/TLS/TCP/IPv4) & compteurs cumulés WebRTC |
| Paramètres persistants | `lib/services/user_settings.dart` | Stockage local des préférences utilisateur (transport, modèle, routage, profil réseau) |
| Contrat moteur WebRTC | `lib/services/webrtc/gemini_webrtc_engine.dart` | Interface abstraite `RTCPeerConnection` / `RTCDataChannel` / `getStats()` |
| Moteur WebRTC natif | `lib/services/webrtc/flutter_webrtc_engine.dart` | `flutter_webrtc 1.8.0`, capture micro, SDP offer/answer, routage audio Android/iOS |
| Transport WebRTC | `lib/services/webrtc/gemini_webrtc_transport.dart` | Signaling HTTP, `auth_tokens`, polling `getStats()`, DataChannel `events` |
| État & diagnostic | `lib/services/webrtc/gemini_connection_state.dart`, `lib/services/webrtc/gemini_diagnostics.dart` | Snapshot non sensible affiché dans `SettingsScreen` |
| Interface diagnostic | `lib/screens/settings_screen.dart` | Réglages + carte diagnostic (aucune télémétrie sur `HomeScreen`) |
| Natif Android | `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/com/jumia/jumia/MainActivity.kt` | Permissions audio et routage voix |

---

## 2. Problèmes réels vérifiés dans le code

### P1 — CRITIQUE : Envoi permanent de silence sur WebSocket
- **Preuve** : `LiveSessionManager._forwardMicChunk` transmettait **chaque** bloc PCM 16 kHz / 16 bits / mono de 100 ms (`3 200 o`) via `controller.sendRealtimeAudio(chunk)` sans détection locale d'activité vocale.
- **Coût mesuré (modèle filaire exact)** : `3 200 o PCM` → `4 268 o Base64 (+33,38 %)` + `110 o` enveloppe JSON + `6 o` en-tête WS + `81 o` TLS/TCP/IPv4 = **`4 465 o / 100 ms`**, soit **`44,65 Ko/s` (~`2,55 MiB/min`)** même pendant le silence complet ou pendant que l'assistant parle.
- **Impact** : Sur une conversation de 10 min avec longs silences (65 % de silence), ~20 MiB d'upload pur étaient gaspillés.

### P2 — CRITIQUE : Envoi de blocs PCM remplis de zéros (Chrome Android `AudioEchoGuard`)
- **Preuve** : `AudioEchoGuard.filterOutgoingPcm` allouait un nouveau `Uint8List(chunk.length)` rempli de zéros pendant toute la parole du modèle + `650 ms` de traîne, puis `LiveSessionManager` encodait et envoyait tout de même ces zéros en Base64 sur WebSocket.
- **Coût mesuré** : Lorsque l'assistant parle 45 % du temps (`27 s/min`), **`1,15 MiB/min` (`1 177 Ko/min`)** de pur silence artificiel étaient alloués et transmis inutilement.

### P3 — ÉLEVÉ : Codec Opus non optimisé dans le SDP WebRTC
- **Preuve** : `FlutterWebRtcEngine.prepareOffer` appelait `pc.createOffer(...)` puis `pc.setLocalDescription(offer)` sans aucun réglage RFC 7587 (`a=fmtp`).
- **Conséquences** :
  - `usedtx` absent (valeur par défaut `0` → pas de transmission discontinue pendant les pauses).
  - Aucun `maxaveragebitrate` (le débit Opus par défaut reste généralement autour de `32 kbps` ou plus en parole active).
  - `stereo=0` et `cbr=0` non explicités.
  - Pas d'option `ptime=40` pour réduire de 50 % le surcoût RTP/SRTP/UDP/IP sur réseau mobile contraint (`2 500 o/s` → `1 250 o/s` en IPv4).

### P4 — ÉLEVÉ : Absence de contrôle adaptatif du bitrate WebRTC (`RTCRtpSender.setParameters`)
- **Preuve** : `GeminiWebRtcEngine` ne disposait d'aucune méthode pour plafonner le bitrate audio sortant en réponse à la perte de paquets, à la gigue ou au RTT remontés par `getStats()`.

### P5 — MOYEN : Télémétrie `getStats()` et ventilation réseau incomplètes
- **Preuve** : `FlutterWebRtcEngine.getMediaStats()` ne lisait que `bytesSent`, `bytesReceived`, `packetsLost` et `jitter`. Manquaient : `packetsSent`, `packetsReceived`, `retransmittedPacketsSent`, `roundTripTime` (`candidate-pair` / `remote-inbound-rtp`), `codec` (`mimeType`, `clockRate`, `channels`, `sdpFmtpLine`) et `targetBitrate`.
- **Preuve supplémentaire** : `BandwidthMeter` ne distinguait pas audio vs contrôle JSON vs silence économisé, et `GeminiDiagnostics._sessionStartedAt` n'était jamais renseigné en mode WebSocket (empêchant le calcul de `conso / min`).

### P6 — FAIBLE : Surcoût de cadrage WebSocket sur mobile contraint
- **Preuve** : Chaque chunk de 100 ms (`3 200 o`) paie **`197 o`** fixes (enveloppe JSON `110 o` + WS `6 o` + TLS/TCP/IPv4 `81 o`). Le regroupement en 200 ms (`6 400 o`) sur profil `Économie` supprime `197 o / 200 ms` (`-2,2 %` de surcoût pur de cadrage, en plus du filtrage VAD).

---

## 3. Ce qui était déjà sain et a été conservé

Aucun des problèmes suivants n'était présent dans le dépôt :
- **Aucune capture vidéo ni envoi d'image accidentel** : `getUserMedia({'audio': ..., 'video': false})` et `offerToReceiveVideo: 0`.
- **Une seule piste micro** (pas de duplication de capture ni de double transcription).
- **STUN uniquement par défaut** (pas de relais TURN/TCP forcé).
- **Transcriptions `interim` déjà ignorées** sur le DataChannel WebRTC.
- **Aucun `debugPrint` en boucle chaude audio** (logs uniquement sur erreurs ou changements d'état, sans clés ni URLs).
- **Sécurité préservée** : `sanitizeSensitiveMessage`, `store: false`, révocation de jeton éphémère, aucune clé en dur.
- **Résilience & reprise** : `JitteredReconnectPolicy`, `sessionResumption` et `contextWindowCompression` déjà présents dans `lib/services/live_connect_config.dart`.
- **Aucune nouvelle dépendance** ajoutée à `pubspec.yaml`.

---

## 4. Contraintes protocolaires et sources officielles vérifiées

| Protocole | Contrainte vérifiée | Décision technique |
| --- | --- | --- |
| **Gemini Live WebSocket (`BidiGenerateContent`)** | JSON + Base64 PCM 16 bits (`16 kHz` in / `24 kHz` out). Les frames WebSocket binaires brutes ne sont **pas** acceptées. | Respect strict du format requis. Optimisation par **VAD local + pre-roll + hangover + suppression des zéros echo-guard + coalescing optionnel 200 ms**. Pas de compression gzip (non supportée par le contrat). |
| **Opus / WebRTC (RFC 7587)** | `usedtx=1`, `useinbandfec=1`, `stereo=0`, `cbr=0`, `maxaveragebitrate`, `maxplaybackrate`, `minptime`, `ptime`/`maxptime`. | Négociation SDP appliquée **une seule fois** avant `setLocalDescription`, uniquement si Opus est présent dans l'offre ; préservation des codecs de repli. |
| **`flutter_webrtc 1.8.0` / `webrtc_interface`** | `RTCRtpSender.parameters` (sync), `RTCRtpEncoding(active, maxBitrate)` (en bps), `await sender.setParameters(params)`, `getStats()` (`codec`, `candidate-pair`, `outbound-rtp`, `inbound-rtp`, `remote-inbound-rtp`). | Adaptation dynamique sans renégociation SDP ni redémarrage de `RTCPeerConnection`. |
| **API `gemini_live` (`2026.12.20`)** | Cache pub absent du conteneur d'audit. | Aucun appel non vérifié (ex. `sendAudioStreamEnd()`) ajouté ; seules les méthodes déjà confirmées (`sendRealtimeAudio`, `sendRealtimeText`, `stopUserSpeaking`, `sendContextUpdate`) sont utilisées. |
| **Référence OpenAI Realtime (VAD/WebRTC)** | Paramètres conceptuels `server_vad` (`threshold`, `prefix_padding_ms`, silence tail) et Opus + TWCC. | Utilisés comme point de repère pour dimensionner le pre-roll (`200–300 ms`) et le hangover (`700–1 100 ms`). |
