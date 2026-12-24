# Audit technique — WebSocket Next-Gen (Live Assistant)

Date : 2026-12-24  
Références officielles vérifiées : **RFC 6455** (WebSocket), **RFC 7692** (`permessage-deflate`), **RFC 7587** (Opus RTP), **RFC 8834** (WebRTC Media Transport / RTP), Google Gemini Live API (`BidiGenerateContent`), et code source installé de `gemini_live: 2026.12.20`, `web_socket_channel: 3.0.3` et Dart SDK `3.14.4`.

---

## 1. Compatibilité réelle des fournisseurs (vérifiée dans le code source)

| Solution étudiée | Compatibilité directe avec Gemini `BidiGenerateContent` | Preuve vérifiée |
| --- | --- | --- |
| **WebSocket Binary Frames (opcode `0x2`)** | **Non** | `gemini_live-2026.12.20/lib/src/live_service.dart` (l. 1053, 1086, 1088, 1107) sérialise systématiquement `realtimeInput.audio` en JSON + `base64Encode(pcmBytes)` et appelle `_channel.sink.add(jsonString)`. L'API officielle Google `BidiGenerateContent` attend des messages JSON `BidiGenerateContentClientMessage`. |
| **Opus sur WebSocket** | **Non (direct)** / **Oui via passerelle** | L'API `BidiGenerateContent` exige du PCM 16 bits (`16 kHz` entrée, `24 kHz` sortie). Transporter Opus sur WebSocket nécessite un backend intermédiaire chargé du transcodage Opus ↔ PCM. |
| **Signal `audioStreamEnd: true`** | **Oui (officiel)** | `LiveSession.sendAudioStreamEnd()` existe dans `live_service.dart:1341`, mais `GeminiLiveSessionController.stopUserSpeaking()` (`live_session_controller.dart:725`) ne l'appelait **pas**. |
| **`permessage-deflate` (RFC 7692)** | **À vérifier par serveur / risqué sur l'endpoint Google** | **Découverte réelle** : `dart:io` `WebSocket.connect` active `CompressionOptions.compressionDefault` par défaut (`websocket.dart:345`), et `web_socket_channel-3.0.3/lib/io.dart:44` + `gemini_live/lib/src/platform/web_socket_service_io.dart` ne le désactivent pas. Selon les proxies/backends Google, l'en-tête `Sec-WebSocket-Extensions: permessage-deflate` peut être ignoré ou négocié. |
| **Coalescing adaptatif** | **Oui** | `LiveSessionManager._forwardMicChunk` peut envoyer les frames d'attaque (`isOnset`) immédiatement à `100 ms` et réserver le regroupement `200 ms` au régime établi `Économie`. |
| **Réduction des métadonnées / contrôle** | **Partiellement déjà optimal** | `lib/services/live_connect_config.dart` n'envoie déjà que les champs canoniques (`prebuilt_voice_config.voice_name`, `language_code`, `sessionResumption`, `contextWindowCompression`). |
| **Gestion TCP (`TCP_NODELAY`)** | **Non exposée par `gemini_live`** | `IOWebSocketChannel` encapsule la `Socket` sous-jacente ; le `WebSocket` Dart SDK n'expose pas de réglage `tcpNoDelay` direct depuis `LiveSessionManager`. |
| **Allocations et copies mémoire** | **Améliorées** | Suppression des zéros `AudioEchoGuard`, `Uint8List.sublistView` zéro copie dans `WsBinaryFrameCodec.tryDecode` et `computePcmRms`, pass-through zéro copie dans `PcmChunkCoalescer` à `coalesceFrames == 1`. |

---

## 2. Évaluation des 9 axes demandés

1. **WebSocket Binary Frames vs Base64** :
   - Impossible directement vers Gemini (`BidiGenerateContent`).
   - En architecture passerelle (`Phone ↔ Backend`), supprimer Base64 (+33,38 %) et l'enveloppe JSON (`110–130 o`) avec un en-tête binaire de `14 o` réduit un appel 10 min normal de **27,08 Mo → 20,04 Mo (`-26,0 %`)** (PCM 100 ms).
   - **RFC 6455 §5.3** : toute frame client → serveur subit un masquage XOR 4 octets (`+4 o` d'en-tête client vs serveur).
2. **Transport Opus via WebSocket** :
   - Architecturalement réalisable uniquement entre **Flutter et un backend dédié**, avec notre module pur Dart `lib/services/ws_binary_frame_codec.dart` (en-tête fixe `14 o`, version, flags `dtx`/`fec`/`speechOnset`/`endOfStream`, codec, `sessionId`, `sequence` uint16, `timestampMs`, `durationMs`, suivi de pertes/doublons/désordre `WsSequenceTracker`).
   - Réduit le trafic mobile sur 10 min normal à **2,59 Mo (`40 ms`)** — quasi identique à WebRTC natif (**2,49 Mo**) — **mais** ajoute un backend transcodeur Opus ↔ PCM.
3. **VAD et DTX avancés** :
   - Intégration de **`isOnset`** (bypass immédiat du coalescing `200 ms` à la reprise vocale / barge-in) et de **`endedUtterance`** (appel unique de `controller.session?.sendAudioStreamEnd()` après le hangover pour les prises de parole `≥ 200 ms`).
4. **Optimisation du framing audio (`20 / 40 / 60 / 100 / 200 ms`)** :
   - `20 ms` sur WebSocket JSON+Base64 est très coûteux (`422,0 kbps` en parole active vs `357,4 kbps` à `100 ms`).
   - Sur **WebSocket direct Gemini**, **`100 ms`** reste l'optimum équilibré latence/en-têtes ; **`200 ms`** n'économise que `8,0 kbps` supplémentaires (`2,2 %`) au prix de `+100 ms` de latence et reste donc cantonné au régime établi du profil `Économie` (désactivé sur `isOnset` / barge-in).
   - Sur **WebSocket Opus passerelle**, **`40 ms`** (`44,6 kbps`) offre le meilleur compromis mobile (vs `64,4 kbps` à `20 ms`, `37,7 kbps` à `60 ms`).
5. **Regroupement adaptatif** :
   - Implémenté dans `LiveSessionManager._forwardMicChunk` : `isOnset` déclenche un envoi immédiat (`100 ms`), tandis que la parole soutenue en mode `Économie` regroupe `2×100 ms`.
6. **Compression WebSocket `permessage-deflate` (RFC 7692)** :
   - Mesures réelles `zlib.deflateRaw` (section 2 de `WEBSOCKET_NEXTGEN_RESULTS.md`) :
     - **Utile** sur JSON de contrôle (`-20,8 %` à `-38,2 %`) et sur **JSON+Base64 PCM** (`-25,2 %` à `-28,9 %` car DEFLATE annule la redondance Base64 !).
     - **Peu rentable** sur PCM binaire brut (`-6,1 %` stateless / `-9,6 %` stateful).
     - **Contre-productive** sur **Opus** (`+5,0 %` à `+10,0 %`) et sur micro-JSON `41 o` (`+4,9 %`).
   - **Sécurité RFC 7692** : ne pas mélanger de jetons/secrets et de texte utilisateur arbitraire dans une même fenêtre DEFLATE persistante (risque CRIME/BREACH).
7. **Réduction des métadonnées** :
   - Déjà minimale dans `live_connect_config.dart` et dans l'en-tête binaire `14 o` (vs `110 o` d'enveloppe JSON).
8. **Gestion TCP & mobilité** :
   - TCP (contrairement à UDP/SRTP en WebRTC, RFC 8834) souffre de *head-of-line blocking* sous perte de paquets cellulaire : même à débit égal, WebRTC natif reste supérieur sur réseau mobile instable.
9. **Passerelle WebRTC/Opus → Backend → WebSocket/PCM → Gemini** :
   - **Trafic téléphone** divisé par **10,9×** (`27,08 Mo → 2,49 Mo` sur 10 min normale, **`-90,8 %`**).
   - **Contrepartie** : le trafic backend ↔ Gemini reste de **`27,08 Mo`**, donc le trafic total mondial (téléphone + serveur) **augmente de `+9,2 %`** (`29,57 Mo`), avec ajout d'un serveur transcodeur (CPU, RAM, coût infra, latence supplémentaire +20 à +80 ms).
   - **Verdict d'ingénierie** : **ne pas ajouter cette passerelle** tant que Google propose **WebRTC natif direct** (`v1beta/interactions/{id}:webrtc`) déjà implémenté dans Live Assistant ! Elle ne se justifie que si un modèle exige exclusivement `BidiGenerateContent` WebSocket ET que la réduction du forfait data mobile des utilisateurs prime sur le coût serveur.
