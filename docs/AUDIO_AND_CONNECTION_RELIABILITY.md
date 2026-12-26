# Fiabilité audio et résilience de connexion — Live Assistant

**Date** : 26 décembre 2026

---

## 1. Isolation des chemins audio

| Transport | Capture micro | Lecture audio | Traitement écho / silence |
|---|---|---|---|
| **LiveKit Cloud (`FlutterLiveKitRoomEngine`)** | WebRTC `AudioCaptureOptions` (`stopAudioCaptureOnMute: true`) | `RemoteAudioTrack` WebRTC | AEC / NS / AGC WebRTC (`useVoiceProcessing`) + `AudioPublishOptions(dtx: opus.useDtx, encoding: maxBitrate)` |
| **WebSocket direct (mode legacy/par défaut)** | `record` (`AudioRecorder`) PCM 16 kHz | `flutter_soloud` PCM 24 kHz | `AudioEchoGuard` + `LocalVadSilenceGate` + `PcmChunkCoalescer` |

**Point positif** : `FlutterLiveKitRoomEngine` garantit l'isolation complète — en mode LiveKit, ni `AudioRecorder` ni `SoLoud` ne sont ouverts, et aucun PCM brut n'est envoyé par WebSocket.

**Note importante sur `AudioEchoGuard` et `LocalVadSilenceGate`** :
- Ces deux composants ne s'appliquent **pas** au transport LiveKit (qui s'appuie sur l'AEC/NS/AGC et le DTX natifs WebRTC).
- Sur le chemin WebSocket, `AudioEchoGuard` (`lib/services/audio_echo_guard.dart`) coupe le micro sortant pendant `650 ms` après parole modèle uniquement lorsque le contournement haut-parleur Android Chrome est actif (pas d'AEC matériel), et `LocalVadSilenceGate` (`lib/services/ws_audio_optimizer.dart`) conserve un pré-roll (`2` à `3` trames) et un hangover (`550` à `1100 ms`) pour ne pas couper les syllabes ni les fins de tour.

---

## 2. Routage audio Android (`MainActivity.kt` + `PlatformAudioRoute`)

- Utilise `AudioManager.MODE_IN_COMMUNICATION`, `AUDIOFOCUS_GAIN` avec `USAGE_VOICE_COMMUNICATION` / `CONTENT_TYPE_SPEECH`.
- Sous Android 12+ (`API >= 31`), privilégie les casques externes (Bluetooth SCO/BLE, filaire, USB, aide auditive) via `setCommunicationDevice(...)`, sinon haut-parleur ou écouteur selon `preferSpeaker`.
- Libère proprement le focus et repasse en `MODE_NORMAL` dans `clearVoiceRoute()` lors de `disconnect()`.
- **Non testable ici** : bascule réelle haut-parleur / écouteur / Bluetooth (aucun téléphone Android disponible).

---

## 3. Résilience, reconnexion et fermeture propre

### A. Côté client Flutter
- **LiveKit (`FlutterLiveKitRoomEngine`)** :
  - Gère `RoomReconnectingEvent`, `RoomAttemptReconnectEvent` (avec compteur et maximum), `RoomReconnectedEvent`, `RoomDisconnectedEvent` (distingue les raisons permanentes : `joinFailure`, `duplicateIdentity`, `participantRemoved`, `roomDeleted`, `reconnectAttemptsExceeded`).
  - `_cleanupRoom` désenregistre les handlers `lk.transcription` et `lk.agent.error`, dispose le listener, coupe le micro, déconnecte et dispose la room avant d'appeler `_clearVoiceRoute()`.
  - Protection anti-réentrance via `_disconnecting` et `_disposed`.
- **WebSocket (`JitteredReconnectPolicy`, `lib/services/reconnect_policy.dart`)** :
  - Backoff exponentiel borné (`500 ms` → `12 s`, `maxAttempts = 5`, facteur `2.0`) avec jitter symétrique `±25 %` pour éviter les tempêtes de reconnexion après `GoAway`.

### B. Côté agent Python LiveKit Cloud (`CA_fvdMCSAAMbN9`)
- **Réveil depuis `Sleeping`** : observé réellement en production (`Sleeping` → `Running`, connexion Gemini en **~997 ms**).
- **Pic de charge cold-start** : le worker a atteint `load: 0.87` (`threshold: 0.7`) brièvement à `13:27:44.060` (marqué indisponible un instant), puis est redescendu à `0.628` à `13:27:45.562`.
- **Rejet propre d'un modèle interdit** : `gemini-live-1` a arrêté le job proprement (`process exiting`) sans boucle ni fallback.
- **Fermeture propre** : `AgentSession closed: reason=CloseReason.JOB_SHUTDOWN error=None` vérifié sur les deux exécutions `gemini-4-live`.
- **Avertissement mineur au teardown** : `RuntimeError: room session transport is closed` dans `remote_session.py:528` (`_write_loop`) après `JOB_SHUTDOWN` (race bénigne côté SDK `livekit-agents 1.9.7`).

---

## 4. Points de vigilance audio/fiabilité avant mise en production

1. **Vérifier l'impact de la collision Opus PT `111` (`usedtx: 1`)** sur la consommation en silence et la stabilité du flux audio.
2. **Tester sur appareil Android réel** :
   - Écho acoustique haut-parleur (barge-in naturel sans auto-interruption).
   - Transition Wi-Fi → 4G/5G et mode avion court (reconnexion LiveKit).
   - Passage en arrière-plan / verrouillage d'écran.
   - Casque Bluetooth et appel téléphonique entrant.
3. **Vérifier le temps de réponse à froid** (cold-start scale-to-zero `Sleeping` → `Running`) : acceptable en test, potentiellement perceptible par un utilisateur public (surveiller ou configurer un réplica chaud si nécessaire).
4. **Rendre `LiveTransportMode.livekit` sélectionnable par défaut** si LiveKit Cloud est le transport cible principal (actuellement `UserSettings` démarre sur `LiveTransportMode.websocket`).

---

## Mise à jour — Finalisation technique (26 décembre 2026)

- **Transport LiveKit WebRTC passé par défaut** pour les nouvelles installations sans écraser les préférences explicites (`websocket` / `webrtc`), tout en préservant intégralement `LocalVadSilenceGate`, `AudioEchoGuard`, `SoLoud`, `PcmChunkCoalescer` et `JitteredReconnectPolicy`.
- **Collision SDP Opus PT `111`** investiguée (voir `docs/OPUS_SDP_INVESTIGATION.md`) : aucune désactivation de DTX ni modification audio destructrice.
- **Préparation Android** : voir `docs/ANDROID_RELEASE_READINESS.md` (signature release, `applicationId`, absence JDK/SDK/`adb`/`clang` dans ce conteneur).
