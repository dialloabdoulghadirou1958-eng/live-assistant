# Architecture — Passerelle Rust (WebRTC/Opus ↔ Gemini Live WebSocket)

Date de vérification : **2026-12-25**  
Sources officielles consultées :
- `webrtc-rs` / `rtc` (Sans-I/O) : https://github.com/webrtc-rs/webrtc et https://github.com/webrtc-rs/rtc
- `pion/webrtc` (Go) : https://github.com/pion/webrtc
- LiveKit Rust SDK : https://github.com/livekit/rust-sdks
- `libopus` (spécification & mémoire) : https://opus-codec.org/docs/
- Axum / Tokio / Serde / `tokio-tungstenite` : https://docs.rs/axum , https://tokio.rs , https://docs.rs/tokio-tungstenite

> **Statut** : étude d'architecture uniquement. **Aucun code Flutter n'a été modifié** et **aucun serveur Rust n'a été compilé ni testé** dans ce conteneur (`rustc`/`cargo` non installés).

---

## 1. Comparaison des piles techniques pour la passerelle

| Solution | Langage / Base | Maintenance (2025–2026) | Build ARM64 (`aarch64-linux`) | Empreinte RAM / session (est.) | Verdict pour Live Assistant |
| --- | --- | --- | --- | --- | --- |
| **`webrtc-rs` (`webrtc` + `rtc` v0.21+)** | **Pur Rust** (noyau Sans-I/O, Rust Edition 2024) | Active (pivot majeur vers Sans-I/O `rtc`) | **Très facile** (aucun C++ `libwebrtc`, cross-compile rapide) | **~3–5 Mo** (avec buffers audio + WS) | **Meilleur choix Rust** si une passerelle dédiée est retenue. |
| **`pion/webrtc` (Go)** | Pur Go | Très mature, référence SFU | Très facile | ~5–8 Mo (GC Go + goroutines) | Alternative solide, plus rapide à prototyper, empreinte RAM légèrement supérieure à Rust. |
| **LiveKit Server + Agent Rust** | Go SFU + `livekit-rust` (bindings C++ `libwebrtc` via `webrtc-sys`) | Très active | **Lourde** (compilation/binaires `libwebrtc` C++) | ~100–300+ Mo de base + ~10–25 Mo/session | **Surdimensionné** pour du 1-à-1 audio mobile sur une VM Always Free 2 OCPU / 12 Go. |
| **WS binaire Opus personnalisé** (codec Dart `ws_binary_frame_codec.dart` déjà prêt) | Rust (`axum` + `tokio-tungstenite`) | Simple | **Triviale** | **~1–2 Mo** | **Plus léger que WebRTC**, mais souffre du **head-of-line blocking TCP** sur 3G/4G instable (contrairement à UDP/SRTP). |

### Note importante sur Opus en Rust
- Utiliser des bindings **`libopus`** matures (ou une implémentation pure Rust maintenue après audit) configurés en **mono, mode `VOIP` (`OPUS_APPLICATION_VOIP`)**, `complexity = 3–4`, **VBR**, **DTX activé**, **in-band FEC activé**.
- **Attention** : le codec pur-Dart `ws_binary_frame_codec.dart` déjà présent dans le projet n'est **pas** requis en mode WebRTC (RTP/SRTP gère déjà séquence, timestamp et FEC), mais reste réutilisable en mode repli WS binaire si UDP est bloqué par un opérateur.

---

## 2. Pipeline audio complet de la passerelle Rust

```text
[Flutter Android]  ──(WebRTC UDP/SRTP, Opus 16 kbps / 40 ms, DTX + FEC)──►  [Oracle Cloud A1.Flex (Rust)]
   │  DataChannel "events" (JSON compact : transcripts, états, erreurs)          │
   │  Signalisation HTTPS POST /v1/session (auth app + offre SDP)                │
                                                                                 ▼
   ┌────────────────────────────────────────────────────────────────────────────────────────┐
   │ Processus unique Rust (Tokio multi-thread, 2 workers = 2 OCPU)                         │
   │                                                                                        │
   │  UPLINK (Téléphone → Gemini) :                                                         │
   │   1. `webrtc-rs` ICE/DTLS/SRTP -> paquets RTP Opus (40 ms, 16 kHz / 48 kHz Horloge RTP)│
   │   2. Jitter buffer adaptatif léger (60–120 ms) + PLC / FEC Opus si paquet perdu        │
   │   3. Décodage `libopus` → PCM i16 mono **16 kHz** (640 éch. / 40 ms)                   │
   │   4. VAD léger serveur (optionnel / ou DTX relayé) + regroupement **100 ms** (3 200 o) │
   │      (bypass immédiat sur attaque vocale / barge-in + `audioStreamEnd: true` fin tour) │
   │   5. Encodage Base64 + JSON `realtimeInput.audio` (`tokio-tungstenite`)                │
   │                                                                                        │
   │  DOWNLINK (Gemini → Téléphone) :                                                       │
   │   1. Réception JSON `BidiGenerateContentServerMessage` (PCM i16 mono **24 kHz**)       │
   │   2. Décodage Base64 → ring buffer PCM 24 kHz borné (ex. 500 ms max, purge sur         │
   │      `interrupted: true` en < 1 ms !)                                                 │
   │   3. Découpage en trames **40 ms** (960 éch. à 24 kHz) — **zéro rééchantillonnage**    │
   │      si l'encodeur Opus est initialisé à **24 kHz** !                                  │
   │   4. Encodage `libopus` (24 kHz mono, 16 kbps, `complexity=3`, DTX, FEC, `VOIP`)       │
   │   5. Paquétisation RTP/SRTP (`webrtc-rs`) → UDP vers Flutter                           │
   │   6. Transcriptions / `turnComplete` / `interrupted` relayés en JSON compact sur       │
   │      DataChannel `"events"`                                                            │
   └────────────────────────────────────────────────────────────────────────────────────────┘
                                                                                 │
                                          (WSS JSON+Base64, PCM 16 kHz↑ / 24 kHz↓)
                                                                                 ▼
                                                            [Gemini Live `BidiGenerateContent`]
```

### Détail clé : zéro rééchantillonnage coûteux
- `libopus` accepte nativement **16 kHz** (décodeur uplink) **et 24 kHz** (encodeur downlink), tous deux compatibles avec l'horloge RTP standard **48 kHz** d'Opus (RFC 7587).
- **Résultat** : pas besoin de resampler logiciel lourd (`rubato`) entre Flutter et Gemini — le décodeur uplink sort directement du PCM **16 kHz** (format exact d'entrée Gemini) et l'encodeur downlink ingère directement du PCM **24 kHz** (format exact de sortie Gemini).

---

## 3. Ce qui est réutilisable dans Live Assistant (sans réécriture inutile)

| Composant existant | Réutilisable dans Arch B (Oracle) ? | Modification éventuelle (hors périmètre actuel) |
| --- | :---: | --- |
| `flutter_webrtc` + `FlutterWebRtcEngine` | **Oui** | Pointer la signalisation SDP vers l'endpoint Oracle `/v1/session` au lieu de `/v1beta/interactions/{id}:webrtc`. |
| `optimizeAudioSdp()` (`sdp_opus_optimizer.dart`) | **Oui** | Déjà prêt pour `12 / 16 / 24 kbps`, `ptime=40/60`, DTX, FEC, mono. |
| `AdaptiveBitrateController` (`network_profile.dart`) | **Oui** | Pilote `setParameters(maxBitrate)` via `getStats()` sans renégociation SDP. |
| `GeminiBackendClient` (`RemoteGeminiBackend`) | **Oui** | Adapter le contrat HTTP pour l'authentification app et l'échange SDP. |
| `LocalVadSilenceGate` / `AudioEchoGuard` | **Mode WS direct uniquement** | Inutiles en mode WebRTC (gérés par DTX/AEC natifs `libwebrtc` côté téléphone). |
| `AudioService` (SoLoud) | **Mode WS direct uniquement** | En WebRTC, la piste audio distante est lue nativement par `libwebrtc`. |
| `ws_binary_frame_codec.dart` | **Optionnel (repli TCP/443)** | Utile si un opérateur mobile guinéen bloque l'UDP WebRTC. |

---

## 4. Coût CPU et mémoire estimé par étape (ARM64 `Neoverse N1` / `A1.Flex`)

| Étape par session active | RAM estimée | CPU estimé (% d'1 OCPU A1) | Source / nature |
| --- | ---: | ---: | --- |
| `webrtc-rs` (`RTCPeerConnection` + ICE/DTLS/SRTP + DataChannel) | 1,5 – 3,0 Mo | 0,5 – 1,5 % | Estimation (sans test réel Oracle) |
| `libopus` décodeur 16 kHz (uplink) | ~10 Ko | ~0,3 – 0,6 % | Benchmark public `libopus` ARM64 |
| `libopus` encodeur 24 kHz (`complexity=3`, downlink) | ~15–20 Ko | ~1,2 – 2,2 % | Benchmark public `libopus` ARM64 |
| Jitter buffer + ring buffer PCM (borné) | 0,5 – 1,0 Mo | < 0,1 % | Calcul exact (500 ms @ 24 kHz ≈ 24 Ko + slots RTP) |
| `tokio-tungstenite` + buffers TLS/Base64/JSON | 1,0 – 1,5 Mo | 0,3 – 0,8 % | Estimation |
| **Total par session active** | **~3,0 – 5,5 Mo** | **~2,3 – 5,2 % d'1 OCPU** | **Estimation théorique** |

---

## 5. Sécurité, fiabilité et réseau mobile (CGNAT Guinée)

- **Aucune clé Gemini dans Flutter** : la clé `GEMINI_API_KEY` reste strictement en variable d'environnement/secret côté Oracle.
- **Authentification & anti-abus** : jeton utilisateur signé (JWT / HMAC court terme) vérifié avant ouverture de `PeerConnection`, limite stricte de sessions simultanées par utilisateur et globale (`max_concurrent_sessions`), rate-limiting par IP sur `/v1/session`.
- **Limites de messages & timeouts** : taille SDP plafonnée (`64 Ko`), timeout ICE (`10 s`), timeout inactivité session (`90 s`), durée max session alignée sur Gemini (`~10 min` avec reprise de session `sessionResumption`).
- **Interruption (`barge-in`)** : à réception de `serverContent.interrupted == true`, la passerelle **purge instantanément** le ring buffer PCM 24 kHz et relaie `{ "type": "interrupted" }` sur le DataChannel `"events"`.
- **CGNAT opérateurs mobiles (Orange/MTN Guinée)** : Oracle disposant d'une **IPv4 publique fixe** avec ports UDP ouverts (ex. `UDP 50000–50500`), le téléphone derrière CGNAT établit une connexion UDP sortante directe sans TURN dans la majorité des cas. Un relais TURN/TLS sur port `443` n'est nécessaire que si un opérateur bloque l'UDP (coût minimal en sur-en-tête : `+4 o/pkt` ChannelData ou cadrage TCP).
- **Confidentialité audio** : aucun enregistrement disque ; buffers PCM strictement en RAM et purgés à la fermeture de session ; TLS 1.3 pour HTTPS/WSS et DTLS-SRTP pour WebRTC.
- **Déploiement gracieux** : signal `SIGTERM` → refus de nouvelles sessions, attente bornée (`30 s`) ou notification `reconnect` sur DataChannel aux sessions actives.
