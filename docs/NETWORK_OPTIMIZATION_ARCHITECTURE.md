# Architecture d'optimisation réseau — Live Assistant

Date : 2026-12-24

---

## 1. Vue d'ensemble des modules

```text
UserSettings (network_data_profile: dataSaver | balanced | highQuality)
   │
   ▼
LiveSessionManager
   ├── [Mode WebSocket] ────────────────────────────────────────────────────┐
   │    AudioEchoGuard.shouldSuppressOutgoing()  → drop sans allocation     │
   │    LocalVadSilenceGate (pre-roll + hangover + noise floor adaptatif)   │
   │    PcmChunkCoalescer (1 frame = zero-copy / 2 frames en mode Économie) │
   │    BandwidthMeter (audio ↑/↓, contrôle JSON ↑/↓, silence économisé)    │
   │                                                                        │
   └── [Mode WebRTC] ───────────────────────────────────────────────────────┤
        GeminiWebRtcTransport                                               │
          ├── prepareOffer(opusConfig)                                      │
          │     └── optimizeAudioSdp() [RFC 7587, 1 seule fois avant local] │
          ├── applyAnswer()                                                 │
          │     └── extractPreferredAudioCodec()                            │
          ├── connect()                                                     │
          │     └── setMaxAudioBitrate(excellent ceiling)                   │
          ├── polling getStats()                                            │
          │     └── AdaptiveBitrateController (hystérésis perte/RTT/gigue)  │
          │           └── RTCRtpSender.setParameters(maxBitrate)            │
          └── BandwidthMeter (RTP bytesSent/Received + DataChannel UTF-8)   │
                                                                            ▼
                                                  GeminiDiagnostics → SettingsScreen
                                                  ("Détails réseau développeur")
```

---

## 2. Profils réseau unifiés (`lib/services/network_profile.dart`)

| Profil | Opus cible (Exc / Moy / Contraint) | `maxplaybackrate` | `ptime` WebRTC | VAD seuil RMS | Hangover / Pre-roll | Coalescing WS | Multiplicateur barge-in |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`Économie`** (`dataSaver`) | `16 / 14 / 12 kbps` | `16 kHz` | `40 ms` | `0,018` | `700 ms` / `2` | `2` (200 ms) | `1,50×` |
| **`Équilibré`** (`balanced`, défaut) | `24 / 18 / 14 kbps` | `24 kHz` | `20 ms` (défaut) | `0,012` | `900 ms` / `3` | `1` (100 ms) | `1,35×` |
| **`Qualité`** (`highQuality`) | `36 / 28 / 20 kbps` | `48 kHz` | `20 ms` (défaut) | `0,008` | `1 100 ms` / `3` | `1` (100 ms) | `1,25×` |

Invariants Opus communs aux 3 profils : `usedtx=1`, `useinbandfec=1`, `stereo=0`, `cbr=0`, `minptime=10`, `maxptime=60`.  
Le plancher vocal ne descend jamais sous `12 kbps` mono afin de préserver l'intelligibilité naturelle.

---

## 3. Pipeline WebRTC (`sdp_opus_optimizer.dart` + `flutter_webrtc_engine.dart`)

1. **Négociation SDP RFC 7587 (unique, sans mutation ultérieure)** :
   - Découverte dynamique du payload type Opus depuis `a=rtpmap`.
   - Réordonnancement de Opus en tête de ligne `m=audio` **en conservant tous les codecs de repli**.
   - Fusion sans doublon des clés `a=fmtp` (`usedtx`, `useinbandfec`, `stereo`, `sprop-stereo`, `cbr`, `maxaveragebitrate`, `maxplaybackrate`, `minptime`).
   - Application optionnelle de `a=ptime` / `a=maxptime` (`40 ms` sur `Économie`).
   - Préservation des fins de ligne CRLF et de toutes les autres sections SDP ; no-op sûr si Opus est absent.
2. **Adaptation dynamique du débit (`AdaptiveBitrateController`)** :
   - Évaluée à chaque poll `getStats()` sur la perte incrémentale (`Δlost / (Δlost + Δrecv)`), la gigue et le RTT.
   - **Descente rapide** : passage à `medium` puis `constrained` après `2` échantillons dégradés consécutifs (ou `1` seul pic de perte `≥ 8 %`).
   - **Remontée prudente** : un seul palier à la fois après `10 s` continues de réseau sain (évite l'oscillation sur 3G/4G instable).
   - **Mécanisme** : `RTCRtpSender.setParameters()` via `sender.parameters` (conserve le `transactionId` requis par `webrtc_interface`) — zéro renégociation SDP.
3. **Collecte `getStats()` enrichie** :
   - `outbound-rtp` : `bytesSent`, `packetsSent`, `retransmittedPacketsSent`, `targetBitrate`, `codecId`.
   - `inbound-rtp` : `bytesReceived`, `packetsReceived`, `packetsLost`, `jitter`.
   - `candidate-pair` (`succeeded` ou `nominated`) : `currentRoundTripTime` (repli sur `remote-inbound-rtp.roundTripTime`).
   - `codec` : `mimeType`, `clockRate`, `channels`, `sdpFmtpLine` (avec repli sur le SDP answer).

---

## 4. Pipeline WebSocket (`ws_audio_optimizer.dart` + `audio_echo_guard.dart`)

1. **Suppression sans allocation pendant l'écho garde Chrome Android** :
   - `AudioEchoGuard.shouldSuppressOutgoing(...)` remplace l'envoi de zéros Base64. Avant abandon de frame, `_coalescer.flush()` vide tout reliquat audio légitime.
2. **Porte de silence locale adaptative (`LocalVadSilenceGate`)** :
   - Calcul RMS normalisé en une passe sans allocation (`ByteData.sublistView`).
   - Plancher de bruit adaptatif (descente rapide `0,88/0,12`, montée lente `0,985/0,015`) plafonné pour éviter tout verrouillage dans un environnement bruyant.
   - **Pre-roll** (`2–3` frames = `200–300 ms`) : évite de couper les consonnes initiales (P, T, K).
   - **Hangover** (`700–1 100 ms`) : préserve les fins de phrases et permet au VAD serveur Gemini de fermer le tour naturellement.
   - **Barge-in full-duplex intact** : le micro n'est jamais coupé lorsque l'assistant parle ; seul `bargeInThresholdMultiplier` (`1,25×–1,50×`) limite les faux réveils d'écho résiduel.
3. **Coalescing optionnel (`PcmChunkCoalescer`)** :
   - `coalesceFrames == 1` (`Équilibré`, `Qualité`) : pass-through zéro copie, zéro latence ajoutée.
   - `coalesceFrames == 2` (`Économie`) : regroupe 200 ms avant encodage Base64+JSON pour réduire le cadrage.
   - Vidé proprement (`flush()`) à chaque transition vers le silence, sur barge-in et à l'arrêt de session.

---

## 5. Télémétrie, ergonomie et invariants de sécurité

- **UI propre** : `HomeScreen` n'affiche aucune métrique technique. Le sélecteur de profil (`Économie` / `Équilibré` / `Qualité`) est intégré dans *Paramètres → Modèle et personnalité*. Les métriques détaillées sont regroupées dans une section repliable **`Détails réseau développeur`** sous *Diagnostic de session* (conso/min, audio ↑/↓, contrôle JSON ↑/↓, silence économisé WS, codec négocié, palier adaptatif, bitrate max, paquets ↑/↓, retransmissions, RTT, avertissement méthodologique).
- **Invariants de sécurité inchangés** : aucune clé API journalisée, `sanitizeSensitiveMessage` actif sur toutes les erreurs, jetons éphémères révoqués à la déconnexion, `store: false`, validation TLS intacte, micro arrêté de façon déterministe à la fermeture.
- **Changement de profil à chaud** : `LiveSessionManager` et `GeminiWebRtcTransport.setDataProfile()` appliquent immédiatement les nouveaux seuils VAD/coalescing ou le nouveau plafond `maxBitrate` sans couper la conversation.

---

## 6. Pistes d'évolution futures (hors périmètre actuel)

1. Vérifier dans le SDK `gemini_live` sur machine Flutter si un signal de fin de flux explicite (ex. `audioStreamEnd`) est exposé et accepté après un long silence pour fermer le tour encore plus vite.
2. Mesurer en conditions réelles (`adb shell dumpsys netstats` + Wireshark) si le backend WebRTC Gemini honore `a=ptime:40` et `usedtx=1` afin d'ajuster finement les profils mobiles.
3. Envisager une détection du type de réseau (Wi-Fi vs cellulaire / `Data Saver` OS) pour proposer automatiquement le profil `Économie` en mobilité.
