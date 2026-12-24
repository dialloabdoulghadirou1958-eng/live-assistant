# Architecture — WebSocket Next-Gen (Live Assistant)

Date : 2026-12-24

---

## 1. Décision architecturale principale

**Conserver les deux transports directs existants sans ajouter de backend transcodeur obligatoire :**
- **WebRTC natif (recommandé sur mobile)** : `2,49 Mo / 10 min` (`Équilibré`), UDP/SRTP anti *head-of-line blocking*, Opus + DTX + ABR.
- **WebSocket direct optimisé (repli / Gemini 4 Live `BidiGenerateContent`)** : `27,08 Mo / 10 min` (`-35,9 %` vs baseline `42,21 Mo`), désormais enrichi avec **bypass immédiat à l'attaque vocale (`isOnset`)** et **signal unique `audioStreamEnd: true`** en fin de prise de parole.
- **Protocole binaire prêt pour passerelle optionnelle (`lib/services/ws_binary_frame_codec.dart`)** : disponible et testé en pur Dart pour le jour où un backend tiers compatible Opus/PCM binaire est déployé (jamais envoyé directement à Gemini).

---

## 2. Pipeline WebSocket direct optimisé (actif aujourd'hui)

```text
Micro PCM 16 kHz / 16 bits / mono (100 ms = 3 200 o)
   │
   ▼
AudioEchoGuard.shouldSuppressOutgoing()
   └── écho Chrome Android → flush reliquat + DROP (zéro allocation / zéro Base64)
   │
   ▼
LocalVadSilenceGate (plancher adaptatif + pre-roll + hangover)
   ├── [silence après hangover, parole >= 2 frames]
   │       ├── flush PcmChunkCoalescer
   │       ├── 1× controller.session?.sendAudioStreamEnd()  (~41 o JSON, tracké)
   │       └── DROP frame silence + recordSavedSilence()
   ├── [isOnset = true (reprise vocale / barge-in)]
   │       └── ENVOI IMMÉDIAT (100 ms, zéro délai de coalescing même en Économie)
   └── [parole soutenue]
           └── PcmChunkCoalescer (1 frame zéro-copie / 2 frames en Économie)
                 └── controller.sendRealtimeAudio(pcmBytes)
```

---

## 3. Format binaire compact pour passerelle optionnelle (`ws_binary_frame_codec.dart`)

En-tête fixe **14 octets big-endian** (RFC 6455 opcode `0x2`) :

```text
Octet  0      : [version:2 = 1][flags:6]
                  bit 0 = dtx
                  bit 1 = fec
                  bit 2 = speechOnset
                  bit 3 = endOfStream
                  bits 4..5 = réservés (0)
Octet  1      : codecId (1 = PCM 16 kHz mono, 2 = PCM 24 kHz mono, 3 = Opus mono)
Octets 2..5   : sessionId  (uint32)
Octets 6..7   : sequence   (uint16, modulo 65536)
Octets 8..11  : timestampMs (uint32)
Octets 12..13 : durationMs (uint16, ex. 20 / 40 / 60 / 100 ms)
Octets 14..N  : payload brut (Uint8List.sublistView zéro copie au décodage)
```

### Règles de robustesse et de sécurité
- **Validation stricte** : `tryDecode()` rejette toute frame `< 14 o`, version inconnue ou `codecId` invalide.
- **Synchronisation et pertes** : `WsSequenceTracker` gère le bouclage `65535 → 0`, compte les paquets manquants (`gapDetected`), doublons (`duplicate`) et arrivées hors ordre (`outOfOrder`).
- **Politique `permessage-deflate` sélective (`shouldSkipDeflate`)** : `true` pour `opusMono` (évite l'expansion `+5–10 %`) et pour toute charge `< 64 o` (évite l'expansion des signaux `endOfStream` / `audioStreamEnd`).
- **Séparation stricte** : ce format n'est **jamais** envoyé vers `generativelanguage.googleapis.com`.

---

## 4. Architecture passerelle optionnelle (non activée)

```text
[Flutter] ──WebRTC/Opus ou WS Binaire Opus (2,5–2,6 Mo/10 min)──► [Backend passerelle]
                                                                          │ transcodage Opus ↔ PCM
                                                                          ▼
                                                  [Gemini BidiGenerateContent] (27,1 Mo/10 min)
```

### Quand activer cette passerelle ?
- **Ne pas activer** lorsque WebRTC natif direct (`v1beta/interactions/{id}:webrtc`) est disponible : ce dernier évite tout serveur transcodeur, toute latence supplémentaire et tout trafic total redondant.
- **Envisager uniquement** si un modèle futur impose `BidiGenerateContent` WebSocket sans alternative WebRTC **et** que l'économie data mobile côté utilisateur final (`-90,4 %` à `-90,8 %`) justifie le coût d'infrastructure serveur (`+9,2 %` egress global + transcodage + exploitation).

---

## 5. Sécurité, compatibilité et régressions

- **Gemini 4 Live** : aucune modification de `live_connect_config.dart`, aucun champ non standard ajouté.
- **Barge-in** : amélioré en mode `Économie` grâce au bypass immédiat `isOnset` (aucun délai de coalescing sur l'interruption).
- **Sécurité** : aucune clé en dur, `sanitizeSensitiveMessage` conservé, jetons éphémères inchangés, note explicite RFC 7692 sur l'isolement des secrets vis-à-vis de `permessage-deflate`.
- **Tests ajoutés** : `test/ws_nextgen_test.dart` (codec binaire, suivi de séquence, transitions `isOnset` / `endedUtterance`, filtre anti-clic mono-frame).
