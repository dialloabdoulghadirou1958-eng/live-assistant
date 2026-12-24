# Architecture — Extreme Bandwidth Optimization (Live Assistant WebSocket)

Date : 2026-12-24

---

## 1. Chaîne de traitement WebSocket (sans backend supplémentaire)

```text
Microphone (PCM 16 kHz mono 16-bit LE)
   │
   ▼
AudioEchoGuard  (Chrome Android HP uniquement : drop frames zéro si modèle parle)
   │
   ▼
LocalVadSilenceGate  (lib/services/ws_audio_optimizer.dart)
   ├─ computePcmStats() : single-pass zéro-allocation (RMS, ZCR, crête, crestFactor)
   ├─ Rejet bruit hors-parole (!_inSpeech) : ronflement < 0.015 ZCR & coups secs > 9.0 crête
   ├─ Pré-roll adaptatif (réduit de 1 frame si noiseFloor > 0.014)
   ├─ Attaque vocale / barge-in -> isOnset = true (court-circuite le coalescing 200 ms)
   └─ Fin hangover (>= 2 frames vocales) -> endedUtterance = true -> sendAudioStreamEnd()
   │
   ▼
PcmChunkCoalescer  (100 ms ou 200 ms en régime établi, contourné sur isOnset)
   │
   ▼
LiveService (gemini_live) + buildWsTransportConnector(...)
   ├─ IO  : WebSocket.connect(compression: CompressionOptions.compressionOff par défaut)
   ├─ Web : WebSocketChannel.connect (extension gérée par le navigateur, non exposée)
   └─ Callback onNegotiated -> GeminiDiagnostics (policyLabel + wsExtensionsNegotiated)
   │
   ▼
wss://generativelanguage.googleapis.com/.../BidiGenerateContent
   │
   ▼ (Downlink PCM 24 kHz JSON+Base64)
AudioService (SoLoud 24 kHz mono, prébuffer 220 ms, ring buffer 30 s, flushPlayback immédiat)
```

---

## 2. Matrice des profils réseau (`lib/services/network_profile.dart`)

| Paramètre | `balanced` (`Équilibré`) | `dataSaver` (`Économie`) | `extremeEconomy` (`Extrême`) | `highQuality` (`Qualité`) |
| --- | :---: | :---: | :---: | :---: |
| **WebRTC Opus max / med / min (kbps)** | 24 / 18 / 14 | 16 / 14 / 12 | **12 / 12 / 12** | 36 / 28 / 20 |
| **WebRTC `ptime` / `maxPtime` (ms)** | défaut (20) / 60 | 40 / 60 | **60 / 60** | défaut (20) / 60 |
| **WebRTC `maxPlaybackRate` (Hz)** | 24 000 | 16 000 | **16 000** | 48 000 |
| **WebRTC DTX / FEC / Mono** | Oui / Oui / Oui | Oui / Oui / Oui | **Oui / Oui / Oui** | Oui / Oui / Oui |
| **WS `speechThresholdRms`** | 0,012 | 0,018 | **0,022** | 0,008 |
| **WS `hangoverDuration` (ms)** | 900 | 700 | **550** | 1 100 |
| **WS `preRollFrames`** (100 ms/frame) | 3 (300 ms) | 2 (200 ms) | **2 (200 ms)** | 3 (300 ms) |
| **WS `coalesceFrames`** (hors `isOnset`) | 1 (100 ms) | 2 (200 ms) | **2 (200 ms)** | 1 (100 ms) |
| **WS `bargeInThresholdMultiplier`** | 1,35 | 1,50 | **1,65** | 1,25 |
| **WS `enableZeroCrossingFilter`** | Non | **Oui** | **Oui** | Non |
| **WS `adaptivePreRoll`** | Oui | Oui | **Oui** | Non |
| **WS `compressionPolicy`** | `off` | `off` | **`off`** | `off` |

### Compromis documentés de `Extreme Economy`
- **Gains** : réduction maximale du trafic silence/bruit sur WS et **`-66,7 %`** d'en-têtes RTP/SRTP/UDP/IPv4 sur WebRTC (`ptime=60 ms` vs `20 ms`).
- **Compromis** :
  - En voix **très basse ou chuchotée**, le seuil `0.022` et le `hangover 550 ms` peuvent retarder légèrement le déclenchement ou couper des respirations/fins de syllabes très douces.
  - En barge-in, le multiplicateur `1.65` demande de parler légèrement plus fort que la voix résiduelle HP (tout en gardant le micro ouvert en full-duplex).
  - En WebRTC `ptime=60 ms`, la latence de paquétisation ajoute `+40 ms` par rapport à `20 ms`.

---

## 3. Politique `WsCompressionPolicy` (`lib/services/ws_transport_connector*.dart`)

- **`WsCompressionPolicy.off`** *(défaut)* : envoie `CompressionOptions.compressionOff` sur `dart:io`. Évite les en-têtes `Sec-WebSocket-Extensions` ignorés par Google et toute allocation zlib inutile.
- **`WsCompressionPolicy.lowMemoryDeflate`** : `clientNoContextTakeover: true`, `clientMaxWindowBits: 12` (fenêtre 4 Ko) — prêt pour un éventuel proxy personnel supportant RFC 7692.
- **`WsCompressionPolicy.defaultDeflate`** : `CompressionOptions.compressionDefault` (fenêtre 32 Ko).
- **Sécurité d'interface** : `WsChannelConnector` est un `typedef` structurellement identique à `gemini_live`'s `WebSocketConnector`, sans import interne ni ajout de nouvelle dépendance à `pubspec.yaml`.

---

## 4. Observabilité développeur (`SettingsScreen`)

Conformément à la règle d'UI épurée (`HomeScreen` inchangé), les indicateurs sont exposés uniquement dans **Paramètres → Détails réseau développeur** :
- **Compression WS** : libellé de la politique active (ex. `Désactivée (direct Google)`).
- **Extensions WS négociées** : valeur exacte retournée par `ws.extensions` (`aucune (refusée/ignorée)` ou la chaîne RFC 7692 si un proxy l'accepte).
- Le sélecteur de profil réseau utilise désormais une **grille 2×2** (`Équilibré` / `Économie`, `Extrême` / `Qualité`), validée sans débordement à `320×640` en thèmes clair et sombre.

---

## 5. Invariants de sécurité et de compatibilité préservés

- **Aucune nouvelle dépendance** ajoutée à `pubspec.yaml`.
- **Aucun Opus envoyé à Gemini** en WebSocket (`PCM 16 kHz` in / `24 kHz` out conservés).
- **Aucun backend supplémentaire** ni stockage côté serveur (`store: false` conservé).
- **Modèles Gemini 4 Live** et instructions système utilisateur inchangés.
- **Barge-in full-duplex** intact (`isOnset` court-circuite immédiatement le regroupement).
- **`sanitizeSensitiveMessage`** actif ; aucune clé API ni jeton logué ou affiché.
