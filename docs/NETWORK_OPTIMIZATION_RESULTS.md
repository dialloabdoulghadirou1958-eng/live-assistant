# Résultats — Optimisation réseau (Live Assistant)

Date : 2026-12-24

> **Transparence méthodologique**  
> L'environnement conteneur dispose de `node`, `npm` et `python3`, mais **ni** du SDK Flutter/Dart, **ni** du SDK Android/Java/émulateur, **ni** de `GEMINI_API_KEY`.  
> - Les chiffres ci-dessous proviennent d'une **simulation déterministe Node.js** reproduisant ligne à ligne `LocalVadSilenceGate`, `PcmChunkCoalescer`, `BandwidthMeter.estimateWebSocketWireBytes` et les formules filaires RTP/SRTP/UDP/IPv4 (RFC 7587).  
> - Les tests `flutter analyze`, `flutter test`, `flutter build apk` et les mesures sur appareil réel avec `GEMINI_API_KEY` sont **non exécutés** dans ce conteneur (section 5).

---

## 1. Paramètres et hypothèses du modèle analytique

| Paramètre | Valeur retenue |
| --- | --- |
| Unité | `Mo` = `MiB` (`1 024 × 1 024 o`), cohérent avec `BandwidthMeter.formatTotal` |
| WebSocket entrée (uplink) | PCM 16 kHz / 16 bits / mono = `3 200 o / 100 ms` → Base64 `4 268 o (+33,38 %)` + JSON `110 o` + WS `6 o` + TLS/TCP/IPv4 `81 o` = **`4 465 o / 100 ms`** (`2,55 Mo/min`) |
| WebSocket sortie (downlink) | PCM 24 kHz / 16 bits / mono = `4 800 o / 100 ms` → Base64 `6 400 o` + JSON `130 o` + WS `4 o` + TLS/TCP/IPv4 `81 o` = **`6 615 o / 100 ms`** |
| Surcoût IPv6 (non inclus par défaut) | `+20 o / paquet` (+200 o/s WS 100 ms ; +1 000 o/s WebRTC 20 ms ; +500 o/s WebRTC 40 ms) |
| WebRTC en-tête/paquet (IPv4) | `IPv4 (20) + UDP (8) + RTP (12) + SRTP tag (10) = 50 o / paquet` |
| WebRTC baseline (avant) | Opus `32 kbps` parole, `16 kbps` silence (`usedtx=0`), `ptime=20 ms` (`50 pkt/s`) |
| WebRTC DTX (après) | `usedtx=1` ≈ `1 paquet CNG / 400 ms` (`2,5 pkt/s × (3 + 50 o)`) pendant le silence |
| Reconnexion (estimation) | WS : `4,5 Ko` (TLS + upgrade) ; WebRTC : `18 Ko` (`auth_tokens` + HTTP SDP + ICE/DTLS) |

> Note : Le client ne contrôle **jamais** le flux descendant serveur WebSocket (PCM 24 kHz imposé par Gemini Live). Pour WebRTC, les deux bornes (serveur ignore vs honore `maxaveragebitrate`/`usedtx`) sont présentées séparément.

---

## 2. Benchmarks WebSocket — Avant vs Après (8 scénarios)

| Scénario | Avant ↑ (Mo) | Avant ↓ (Mo) | Avant Total (Mo) | Équilibré ↑ (Mo) | Équilibré Total (Mo) | Gain Équilibré (↑ / Total) | Économie ↑ (Mo) | Économie Total (Mo) | Gain Économie (↑ / Total) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 min normale | 2,55 | 1,67 | 4,23 | 1,07 | 2,75 | **-58,0 % / -35,1 %** | 0,99 | 2,66 | **-61,2 % / -37,0 %** |
| 5 min normale | 12,77 | 8,33 | 21,11 | 5,20 | 13,53 | **-59,3 % / -35,9 %** | 4,79 | 13,12 | **-62,5 % / -37,8 %** |
| 10 min normale | 25,55 | 16,66 | 42,21 | 10,41 | 27,07 | **-59,3 % / -35,9 %** | 9,59 | 26,25 | **-62,5 % / -37,8 %** |
| 10 min longs silences (65 %) | 25,55 | 7,58 | 33,13 | 5,22 | 12,80 | **-79,5 % / -61,4 %** | 4,74 | 12,32 | **-81,5 % / -62,8 %** |
| 10 min interruptions fréq. | 25,55 | 18,93 | 44,48 | 19,57 | 38,51 | **-23,4 % / -13,4 %** | 17,91 | 36,84 | **-29,9 % / -17,2 %** |
| 10 min mobile faible débit | 25,55 | 16,66 | 42,21 | 10,41 | 27,07 | **-59,3 % / -35,9 %** | 9,59 | 26,25 | **-62,5 % / -37,8 %** |
| 10 min perte paquets 5 % | 25,55 | 16,66 | 42,21 | 10,41 | 27,07 | **-59,3 % / -35,9 %** | 9,59 | 26,25 | **-62,5 % / -37,8 %** |
| 10 min + 2 reconnexions | 25,56 | 16,67 | 42,22 | 10,42 | 27,09 | **-59,2 % / -35,9 %** | 9,59 | 26,26 | **-62,5 % / -37,8 %** |

Gains additionnels mesurés sur WebSocket :
- **Suppression des zéros `AudioEchoGuard` (Chrome Android, modèle 45 % du temps)** : **`1,15 Mo/min` (`1 177 Ko/min`)** éliminés.
- **Coalescing `100 ms → 200 ms` (`Économie`)** : `8 930 o` → `8 733 o` par 200 ms de parole (**`-197 o`**, soit **`-2,2 %`** d'en-têtes purs, +100 ms de latence de paquétisation).

---

## 3. Benchmarks WebRTC (Opus RFC 7587) — Avant vs Après (8 scénarios)

> Le tableau principal suppose que le serveur distant honore `maxaveragebitrate` et `usedtx=1` négociés en SDP. La sensibilité si le serveur ignore ces hints est donnée juste en dessous.

| Scénario | Avant ↑ (Mo) | Avant Total (Mo) | Équilibré ↑ (gain) | Équilibré Total (gain) | Économie ↑ (gain) | Économie Total (gain) | Économie ↑ (Mo/min) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 min normale | 0,30 | 0,60 | 0,11 (**-62,8 %**) | 0,25 (**-58,0 %**) | 0,07 (**-77,3 %**) | 0,15 (**-74,5 %**) | 0,07 |
| 5 min normale | 1,47 | 3,01 | 0,53 (**-64,0 %**) | 1,25 (**-58,6 %**) | 0,32 (**-78,0 %**) | 0,76 (**-74,9 %**) | 0,06 |
| 10 min normale | 2,94 | 6,03 | 1,06 (**-64,0 %**) | 2,49 (**-58,6 %**) | 0,65 (**-78,0 %**) | 1,51 (**-74,9 %**) | 0,06 |
| 10 min longs silences (65 %) | 2,75 | 5,56 | 0,54 (**-80,4 %**) | 1,23 (**-77,8 %**) | 0,35 (**-87,4 %**) | 0,78 (**-85,9 %**) | 0,03 |
| 10 min interruptions fréq. | 3,24 | 6,40 | 1,87 (**-42,4 %**) | 3,49 (**-45,5 %**) | 1,12 (**-65,5 %**) | 2,09 (**-67,3 %**) | 0,11 |
| 10 min mobile faible débit (`medium`) | 2,97 | 6,05 | 0,94 (**-68,4 %**) | 2,37 (**-60,9 %**) | 0,61 (**-79,3 %**) | 1,48 (**-75,6 %**) | 0,06 |
| 10 min perte paquets 5 % (`constrained`) | 3,00 | 6,09 | 0,86 (**-71,4 %**) | 2,29 (**-62,4 %**) | 0,58 (**-80,7 %**) | 1,44 (**-76,3 %**) | 0,06 |
| 10 min + 2 reconnexions | 2,96 | 6,06 | 1,08 (**-63,6 %**) | 2,53 (**-58,3 %**) | 0,67 (**-77,5 %**) | 1,55 (**-74,4 %**) | 0,07 |

### Sensibilité serveur WebRTC (10 min normale : parole 192 s ↑, 264 s ↓)

| Profil | Uplink (contrôle client exact) | Total si le serveur **ignore** SDP/DTX | Total si le serveur **honore** SDP/DTX |
| --- | ---: | ---: | ---: |
| Baseline (32 kbps, 20 ms, DTX off) | 2,94 Mo | 6,03 Mo (`0,60 Mo/min`) | 6,03 Mo (`0,60 Mo/min`) |
| `Qualité` (36 kbps, 20 ms, DTX on) | 1,34 Mo (**-54,6 %**) | 4,42 Mo (**-26,7 %**) | 3,15 Mo (**-47,8 %**) |
| `Équilibré` (24 kbps, 20 ms, DTX on) | 1,06 Mo (**-64,0 %**) | 4,14 Mo (**-31,2 %**) | 2,49 Mo (**-58,6 %**) |
| `Économie` (16 kbps, 40 ms, DTX on) | 0,65 Mo (**-78,0 %**) | 3,73 Mo (**-38,1 %**) | 1,51 Mo (**-74,9 %**) |

### Comparaison directe WebRTC vs WebSocket (10 min normale, profil `Équilibré`)
- WebSocket (avant → après) : **`42,21 Mo` → `27,07 Mo`** (`4,22 → 2,71 Mo/min`)
- WebRTC (avant → après) : **`6,03 Mo` → `2,49 Mo` à `4,14 Mo`** (`0,25–0,41 Mo/min`)
- **Avantage structurel WebRTC vs WebSocket** : **`6,5×` à `10,9×` moins de données** grâce à Opus + DTX au lieu de PCM 16/24 kHz en Base64/JSON.

### Gain d'en-têtes RTP/SRTP/UDP (`ptime=20 ms` → `40 ms` sur `Économie`)
- IPv4 (`50 o/pkt`) : `2 500 o/s (20 kbps)` → **`1 250 o/s (10 kbps)`** (**`-50,0 %`** d'en-têtes)
- IPv6 (`70 o/pkt`) : `3 500 o/s (28 kbps)` → **`1 750 o/s (14 kbps)`** (**`-50,0 %`** d'en-têtes)
- Compromis latence : `+20 ms` de paquétisation sur `Économie` uniquement (`Équilibré` et `Qualité` restent à `20 ms`).

---

## 4. Vérifications statiques exécutées dans le conteneur

- Contrôle Python sur **57 fichiers `.dart`** (`lib/` + `test/`) : **0 erreur** d'import relatif/package, **0 déséquilibre** de délimiteurs (`{}`, `()`, `[]`), **0 usage** de `utf8` sans `dart:convert`.
- Bugs de compilation interceptés et corrigés avant livraison :
  1. `lib/services/webrtc/sdp_opus_optimizer.dart` : import corrigé (`network_profile.dart` → `../network_profile.dart`).
  2. `test/conversation_history_test.dart` : `_StubWebRtcEngine` mis à jour (`opusConfig` et `setMaxAudioBitrate`).
  3. `lib/services/webrtc/gemini_diagnostics.dart` + `lib/services/live_session_manager.dart` : ajout de `markSessionStarted()` / `markSessionEnded()` pour afficher correctement `Conso / min (est.)` en mode WebSocket.
- Couverture `implements GeminiWebRtcEngine` : 4/4 implémentations (`flutter_webrtc_engine.dart`, `webrtc_transport_test.dart`, `audio_routing_test.dart`, `conversation_history_test.dart`) alignées sur le nouveau contrat.

---

## 5. Non exécuté dans ce conteneur (à lancer sur poste Flutter/Android)

| Commande / Test | Statut | Raison |
| --- | --- | --- |
| `flutter analyze` | Non exécuté | SDK Flutter/Dart absent |
| `flutter test` (dont `test/network_optimization_test.dart`) | Non exécuté | SDK Flutter/Dart absent |
| `flutter build apk --release` | Non exécuté | SDK Android/Java/Flutter absents |
| Mesure réelle Wireshark / `adb shell dumpsys netstats` / `getStats()` avec `GEMINI_API_KEY` | Non exécuté | Aucune clé API ni appareil physique |
| Validation qualitative barge-in / coupure début de phrase en bruit ambiant | Non exécuté | Nécessite test micro réel |

### Limites techniques restantes
1. Le downlink WebSocket (PCM 24 kHz Base64) reste imposé par l'API Google `BidiGenerateContent` ; pour une consommation minimale sur mobile, le transport **WebRTC** reste de loin préférable.
2. Certains serveurs distants WebRTC peuvent ignorer `a=ptime:40` ou `usedtx=1` en réponse SDP (`setRemoteDescription`). La carte **"Détails réseau développeur"** permet de vérifier en conditions réelles le codec négocié (`fmtp`), le bitrate appliqué et le RTT.
3. Le comptage applicatif / `getStats()` n'inclut pas le trafic STUN/TURN externe ni les retransmissions radio cellulaires (avertissement affiché explicitement dans l'UI via `BandwidthSnapshot.measurementCaveat`).
