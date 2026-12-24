# Audit — Extreme Bandwidth Optimization (Live Assistant WebSocket)

Date : 2026-12-24  
Portée : Transport **Gemini Live `BidiGenerateContent` (WebSocket direct, sans backend personnel)** — dépôt Live Assistant (`jumia`, Flutter / Dart `3.14.4`).

---

## 1. Documentations officielles et RFC vérifiées

| Source | Contrainte / comportement vérifié | Impact sur Live Assistant |
| --- | --- | --- |
| Gemini Live API (`ai.google.dev/gemini-api/docs/live`) | Audio entrant strictement **PCM 16 bits LE, mono, 16 kHz** encodé en Base64 dans JSON (`realtimeInput.audio`). Audio sortant **PCM 16 bits LE, mono, 24 kHz** en Base64 dans JSON. Support de `realtimeInputConfig.automaticActivityDetection` et `audioStreamEnd: true`. | **Impossible** d'envoyer de l'Opus ou des frames binaires brutes directement à Gemini. Toute réduction sur le fil doit venir de la suppression du silence/bruit, du regroupement, ou de la compression de transport si négociée. |
| Google Cloud Live API (`send-audio-video-streams`) | Confirmation des formats PCM et de la fermeture de flux audio (`audioStreamEnd`). | Utilisé via le signal unique `endedUtterance` → `sendAudioStreamEnd()`. |
| Dart `CompressionOptions` (`dart:io`) | Par défaut `CompressionOptions.compressionDefault` active `permessage-deflate` (fenêtre 32 Ko, `context_takeover` autorisé). | Risque d'allouer inutilement des contextes zlib et d'alourdir le handshake si le serveur refuse l'extension. |
| Dart `WebSocket` (`dart:io`) | `ws.extensions` expose exactement l'en-tête `Sec-WebSocket-Extensions` accepté par le serveur. | Désormais capturé et affiché dans **Paramètres → Détails réseau développeur**. |
| RFC 6455 (WebSocket) | Masque obligatoire **4 o** sur chaque frame client → serveur + en-tête WS (2–10 o). | En-tête montant filaire modélisé : IPv4 (20 o) + TCP (20 o) + TLS (29 o) + WS (8 o) = **77 o/frame**. Descendant : **73 o/frame**. |
| RFC 7692 (`permessage-deflate`) | Extension optionnelle négociée au handshake HTTP 101 (`Sec-WebSocket-Extensions`). | Doit être **vérifiée empiriquement** avec le serveur réel, jamais supposée active. |
| RFC 7587 (Opus) | Référence codec mobile (`12–36 kbps`, DTX, VBR, FEC, `ptime` 20/40/60 ms). | Utilisée pour le mode **WebRTC natif** de référence et le profil `extremeEconomy` (`12 kbps`, `ptime=60`). |

---

## 2. Sondage réel `permessage-deflate` sur `generativelanguage.googleapis.com`

Test **réel exécuté en direct** dans ce conteneur (sans `GEMINI_API_KEY`, sur le handshake HTTP 101 Upgrade uniquement) :

| Client / en-tête demandé | Statut HTTP | `Sec-WebSocket-Extensions` reçu | Verdict |
| --- | :---: | --- | --- |
| Node.js — `permessage-deflate` (défaut) | `101` | *(absent)* | **NON négocié** |
| Node.js — `permessage-deflate; client_max_window_bits=15` | `101` | *(absent)* | **NON négocié** |
| Node.js — `permessage-deflate; client_no_context_takeover` | `101` | *(absent)* | **NON négocié** |
| Node.js — `permessage-deflate; client_max_window_bits=12` | `101` | *(absent)* | **NON négocié** |
| Dart SDK `3.14.4` — `WebSocket.connect(..., compression: CompressionOptions.compressionDefault)` | `readyState=1` | `ws.extensions == ""` | **NON négocié** |

**Décision d'ingénierie** :
1. Passer explicitement **`CompressionOptions.compressionOff`** par défaut (`WsCompressionPolicy.off`) dans `lib/services/ws_transport_connector_io.dart`. Cela supprime l'en-tête inutile au handshake et évite toute allocation zlib dormante côté mobile.
2. Conserver la politique **`WsCompressionPolicy`** (`off`, `lowMemoryDeflate`, `defaultDeflate`) et le callback `onNegotiated` branchés dans `LiveSessionManager` et affichés dans `SettingsScreen`, afin que tout futur proxy (ou activation côté Google) soit immédiatement détecté et mesurable.

---

## 3. Audit de l'existant (sans réimplémentation)

| Composant inspecté | Déjà présent et conservé tel quel | Point d'amélioration identifié / traité |
| --- | --- | --- |
| `LiveSessionManager` | `sessionResumption`, `contextWindowCompression`, bypass `isOnset` sur regroupement, signal unique `audioStreamEnd`, gardes `_ownsDiagnostics` / `_disposed`, `stop(archiveHistory: false)` sur `startNewChat()`, `sanitizeSensitiveMessage`. | Remplacé l'instanciation implicite de `GoogleGenAI` par `LiveService(connector: buildWsTransportConnector(...))` pour maîtriser et observer `CompressionOptions` et `ws.extensions`. Champ `_liveService` inutile retiré (`unused_field`). |
| `LocalVadSilenceGate` (`ws_audio_optimizer.dart`) | Plancher de bruit adaptatif, buffer de pré-roll, hangover, `isOnset`, `endedUtterance` (`>= 2` trames vocales), multiplicateur `bargeInThresholdMultiplier`. | Ajout de `PcmFrameStats` / `computePcmStats` **en une seule passe zéro-allocation** (`rms`, `zeroCrossingRate`, `peakAbs`, `crestFactor`), rejet des ronflements basse fréquence (50–60 Hz) et coups secs avant entrée en parole (`!_inSpeech`), et pré-roll adaptatif en pièce bruyante. |
| `AudioEchoGuard` | Protection anti-écho Chrome Android (rejet de trames zéro pendant la lecture HP, `~1,15 Mo/min`). | Conservé intact. |
| `NetworkDataProfile` (`network_profile.dart`) | `balanced`, `dataSaver`, `highQuality` avec contrôleur de débit adaptatif WebRTC à hystérésis. | Ajout du profil **`extremeEconomy`** (`Extrême`) : Opus `12/12/12 kbps` `ptime=60` côté WebRTC, VAD strict `0.022`, hangover `550 ms`, filtre ZCR/crête actif, pré-roll adaptatif et `WsCompressionPolicy.off` côté WS. |
| `AudioService` (`lib/services/audio_service.dart`) | Flux unique SoLoud 24 kHz mono, prébuffer `220 ms`, ring buffer borné `30 s`, `_playChain` protégé par époque pour `flushPlayback()` instantané. | Déjà propre, aucune modification nécessaire. |
| `SettingsScreen` | Section `"Détails réseau développeur"` déjà isolée hors de `HomeScreen`. | Ajout des lignes `Compression WS` et `Extensions WS négociées`. Passage du sélecteur de profils en **grille 2×2** (aucun débordement à `320×640`). |

---

## 4. Audit du trafic descendant (`gemini_live-2026.12.20`)

Inspection de `/home/appuser/.pub-cache/hosted/pub.dev/gemini_live-2026.12.20/lib/src/utils/live_session_controller.dart` (paquet externe en lecture seule, non modifié) :

- **Lignes 476–481** : à réception de `serverContent.interrupted == true`, le contrôleur vide bien `_currentTurnAudioBuffer` et marque `_isInterrupted = true`.
- **Quirk subtil observé (lignes 476–515)** : si une même trame JSON contient à la fois `interrupted: true` et des fragments `modelTurn.parts` audio résiduels, le code réinitialise `_isInterrupted` et émet ces octets. Côté application, `AudioService.flushPlayback()` garde la main sur la coupure locale.
- **Allocations / copies (lignes 511–512 et 584–586)** : `Uint8List.fromList(base64Decode(...))` duplique chaque fragment PCM 24 kHz et l'accumule dans `_currentTurnAudioBuffer` jusqu'à `turnComplete` (`toWavBytes()`). Comme ce fichier réside dans `pub-cache`, **aucune rustine risquée** n'a été appliquée au package externe. Ce coût mémoire/CPU est à documenter dans le cadre d'une future contribution amont ou d'une migration vers WebRTC.
- **Contrôle de volume descendant impossible en direct Google WS** : Gemini Live envoie du PCM **24 kHz** en JSON+Base64 (`48 000 o/s` bruts → `64 000 o/s` Base64 → `~65,7 Ko/s` filaire avec JSON+WS+TLS+TCP+IP). Sans compression côté serveur ni passage à WebRTC, aucun réglage client ne peut réduire ce flux pendant que le modèle parle.

---

## 5. Limites de l'environnement d'audit

- **Non exécutables dans ce conteneur** : tests sur téléphone Android physique, profilage CPU/RAM mobile, capture `adb dumpsys netstats` / Wireshark, et sessions vocales authentifiées (`GEMINI_API_KEY` absente de l'environnement).
- Toutes les mesures matérielles et opérateur réelles restent donc marquées **non exécutées** dans `docs/EXTREME_BANDWIDTH_RESULTS.md`.
