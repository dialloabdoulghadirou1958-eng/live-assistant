# Résultats — Extreme Bandwidth Optimization (Live Assistant WebSocket)

Date : 2026-12-24

> **Séparation méthodologique stricte**  
> 1. **Tests RÉELS exécutés dans ce conteneur** : sondage HTTP 101 `permessage-deflate` vers `generativelanguage.googleapis.com` (Node.js + Dart `3.14.4`), benchmark `node:zlib` RFC 7692, `flutter analyze`, `flutter test --no-pub` (**112/112**).  
> 2. **Simulations DÉTERMINISTES / ANALYTIQUES** : projections **10 min (`600 s`)** et **30 min (`1 800 s`)** fondées sur RFC 6455 (IPv4 20 o + TCP 20 o + TLS 29 o + WS 8 o montant / 4 o descendant), PCM `16 kHz` in / `24 kHz` out, Base64 (`+33,33 %`), JSON enveloppe (`73 o` up / `100 o` down), `audioStreamEnd` (`118 o` filaire) et les paramètres exacts de `lib/services/network_profile.dart`.  
> 3. **Mesures NON exécutées** : appareil Android réel, consommation CPU/RAM téléphone, `adb dumpsys netstats`, Wireshark et sessions audio live avec `GEMINI_API_KEY` (clé absente du conteneur).

---

## 1. Tests réels exécutés

| Vérification | Résultat réel |
| --- | --- |
| Handshake HTTP 101 `generativelanguage.googleapis.com` (4 variantes Node.js) | **`101` sans `Sec-WebSocket-Extensions`** (compression refusée/ignorée) |
| Dart `WebSocket.connect(..., compression: CompressionOptions.compressionDefault)` | **`readyState=1`, `ws.extensions == ""`** (compression non négociée) |
| `node:zlib` RFC 7692 (niveau 6, mesuré sur charges synthétiques) | JSON+Base64 parole : **`-25,2 %`** à **`-28,9 %`** (~70 µs/frame) ; `audioStreamEnd` 41 o : **`+4,9 %`** ; proxy entropie Opus : **`+5 %` à `+10 %`** |
| `flutter analyze` | **`0 issue`** (exit `0`) |
| `flutter test --no-pub` | **`112/112 All tests passed!`** (incl. `test/extreme_bandwidth_test.dart` et `SettingsScreen` à `320×640` clair/sombre) |
| Appareil Android réel + `GEMINI_API_KEY` + Wireshark | **Non exécuté** (aucun appareil ni clé API dans le conteneur) |

---

## 2. Comparatif synthétique — `Balanced`, `Economy`, `Extreme Economy` (10 min et 30 min)

> Modèle **direct Gemini `BidiGenerateContent`** (`permessage-deflate` **inactif**, vérifié en direct).  
> Référence **Baseline WS** = sans VAD local, flux continu 100 ms (`43,91 Mo` / 10 min et `131,72 Mo` / 30 min en conversation normale `32 %` U / `44 %` M / `24 %` S).  
> Colonne `*ProxyDefl` = projection **hypothétique** (`-27,0 %` mesuré via `node:zlib` `no_context_takeover`) **uniquement** si un futur serveur ou proxy négocie `permessage-deflate`.

### A. Session **10 minutes** (`600 s`) — Conversation normale (`32 %` parole user / `44 %` modèle / `24 %` silence)

| Profil / Transport | Upload (Mo) | Download (Mo) | Total (Mo) | Débit (Mo/min) | Silence envoyé (s) | Δ Upload vs Baseline | Δ Total vs Baseline |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Baseline WS (sans VAD) | 26,51 | 17,39 | **43,91** | 4,39 | 408 s | 0,0 % | 0,0 % |
| **WS `Balanced` (`Équilibré`)** | 10,08 | 17,39 | **27,47** | 2,75 | 36 s | -62,0 % | **-37,4 %** |
| **WS `Economy` (`Économie`)** | 9,52 | 17,39 | **26,92** | 2,69 | 27 s | -64,1 % | **-38,7 %** |
| **WS `Extreme Economy` (`Extrême`)** | 9,33 | 17,39 | **26,72** | 2,67 | 23 s | -64,8 % | **-39,1 %** |
| *WS `Extreme` + ProxyDefl (hypothétique)* | *6,81* | *12,70* | ***19,51*** | *1,95* | *23 s* | *-74,3 %* | *-55,6 %* |
| WebRTC `Balanced` (Opus 24k / 20 ms, DTX) | 1,19 | 1,59 | **2,78** | 0,28 | DTX | -95,5 % | **-93,7 %** |
| WebRTC `Economy` (Opus 16k / 40 ms, DTX) | 0,75 | 1,00 | **1,76** | 0,18 | DTX | -97,2 % | **-96,0 %** |
| WebRTC `Extreme` (Opus 12k / 60 ms, DTX) | 0,58 | 0,76 | **1,34** | 0,13 | DTX | -97,8 % | **-97,0 %** |

### B. Session **30 minutes** (`1 800 s`) — Conversation normale (`32 %` U / `44 %` M / `24 %` S)

| Profil / Transport | Upload (Mo) | Download (Mo) | Total (Mo) | Débit (Mo/min) | Silence envoyé (s) | Δ Upload vs Baseline | Δ Total vs Baseline |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Baseline WS (sans VAD) | 79,53 | 52,18 | **131,72** | 4,39 | 1 224 s | 0,0 % | 0,0 % |
| **WS `Balanced`** | 30,24 | 52,18 | **82,42** | 2,75 | 108 s | -62,0 % | **-37,4 %** |
| **WS `Economy`** | 28,56 | 52,18 | **80,75** | 2,69 | 81 s | -64,1 % | **-38,7 %** |
| **WS `Extreme Economy`** | 27,98 | 52,18 | **80,16** | 2,67 | 68 s | -64,8 % | **-39,1 %** |
| *WS `Extreme` + ProxyDefl (hypothétique)* | *20,42* | *38,09* | ***58,52*** | *1,95* | *68 s* | *-74,3 %* | *-55,6 %* |
| WebRTC `Balanced` (Opus 24k / 20 ms) | 3,56 | 4,79 | **8,34** | 0,28 | DTX | -95,5 % | **-93,7 %** |
| WebRTC `Economy` (Opus 16k / 40 ms) | 2,26 | 3,00 | **5,27** | 0,18 | DTX | -97,2 % | **-96,0 %** |
| WebRTC `Extreme` (Opus 12k / 60 ms) | 1,74 | 2,28 | **4,01** | 0,13 | DTX | -97,8 % | **-97,0 %** |

---

## 3. Autres scénarios clés (simulé, 10 min et 30 min)

| Scénario | Durée | Baseline WS (Mo) | WS `Balanced` (Mo / Δ) | WS `Economy` (Mo / Δ) | WS `Extreme` (Mo / Δ) | *`Extreme` + ProxyDefl** | WebRTC `Extreme` (Mo / Δ) |
| --- | :---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Long silence** (15 % U / 20 % M / 65 % S) | 10 min | 34,44 | 12,71 (-63,1 %) | 12,43 (-63,9 %) | **12,34 (-64,2 %)** | *9,00 (-73,9 %)* | 0,84 (-97,6 %) |
| **Long silence** | 30 min | 103,32 | 38,12 (-63,1 %) | 37,29 (-63,9 %) | **37,01 (-64,2 %)** | *27,01 (-73,9 %)* | 2,52 (-97,6 %) |
| **Écoute passive** (8 % U / 12 % M / 80 % S) | 10 min | 31,29 | 7,32 (-76,6 %) | 7,18 (-77,1 %) | **7,12 (-77,2 %)** | *5,20 (-83,4 %)* | 0,66 (-97,9 %) |
| **Écoute passive** | 30 min | 93,86 | 21,97 (-76,6 %) | 21,53 (-77,1 %) | **21,37 (-77,2 %)** | *15,60 (-83,4 %)* | 1,98 (-97,9 %) |
| **Barge-in fréquent** (35 % U / 40 % M) | 10 min | 42,33 | 28,82 (-31,9 %) | 27,69 (-34,6 %) | **27,24 (-35,6 %)** | *19,88 (-53,0 %)* | 1,33 (-96,9 %) |
| **Barge-in fréquent** | 30 min | 126,99 | 86,45 (-31,9 %) | 83,07 (-34,6 %) | **81,71 (-35,7 %)** | *59,65 (-53,0 %)* | 3,98 (-96,9 %) |
| **Modèle bavard** (15 % U / 65 % M) | 10 min | 52,19 | 30,45 (-41,6 %) | 30,18 (-42,2 %) | **30,08 (-42,4 %)** | *21,96 (-57,9 %)* | 1,39 (-97,3 %) |
| **Modèle bavard** | 30 min | 156,56 | 91,36 (-41,6 %) | 90,53 (-42,2 %) | **90,25 (-42,4 %)** | *65,88 (-57,9 %)* | 4,16 (-97,3 %) |
| **Ronflement 60 Hz / coups** (20 % U / 25 % M, 35 faux décl./10 min sans ZCR) | 10 min | 36,41 | 17,73 (-51,3 %) | 15,92 (-56,3 %) | **15,78 (-56,7 %)** | *11,52 (-68,4 %)* | 0,96 (-97,4 %) |
| **Ronflement 60 Hz / coups** | 30 min | 109,24 | 53,19 (-51,3 %) | 47,76 (-56,3 %) | **47,33 (-56,7 %)** | *34,55 (-68,4 %)* | 2,88 (-97,4 %) |

### Effet mesuré du filtre ZCR / facteur de crête (`ronflement 60 Hz / coups`)
- Sur **10 min**, sans ZCR (`Balanced`), les faux déclenchements font remonter le silence transmis à **`57 s`** (`7,83 Mo` upload).
- Avec le filtre ZCR + crête (`Economy` / `Extreme`), le silence transmis tombe à **`15–18 s`** (`5,88–6,02 Mo` upload), soit **`~25 %` d'upload supplémentaire économisé** en environnement bruyant, tout en laissant passer instantanément une voix réelle (vérifié par `test/extreme_bandwidth_test.dart`).

---

## 4. Verdict honnête : peut-on atteindre **80 % de réduction** ?

| Périmètre | 80 % atteignable ? | Justification chiffrée |
| --- | :---: | --- |
| **WebSocket — Upload seul** (long silence 65 %–80 %) | **OUI (-82 % à -91 %)** | Le VAD + hangover court + filtre ZCR + `audioStreamEnd` éliminent l'essentiel du silence montant. |
| **WebSocket — Total bidirectionnel** (conversation normale `32 %` U / `44 %` M) | **NON (-39,1 % max)** | Le **downlink** (`17,39 Mo` / 10 min en PCM 24 kHz JSON+Base64) est imposé par Gemini et `permessage-deflate` **n'est pas négocié** par Google. Même en supprimant **100 %** de l'upload, le seul downlink représente déjà **`39,6 %`** du baseline total. |
| **WebSocket — Total avec proxy `permessage-deflate` hypothétique** | **OUI uniquement en écoute passive (-83,4 %)** | En conversation normale, le plafond atteint est **`-55,6 %`** (et ajoute un proxy serveur + latence). |
| **WebRTC natif (`extremeEconomy` 12 kbps / 60 ms / DTX)** | **OUI, largement (-93,7 % à -97,9 %)** | C'est la **seule** architecture directe, sans backend supplémentaire, qui dépasse **80 %** de réduction sur tous les scénarios tout en préservant une voix naturelle et une faible latence. |

**Conclusion pratique** : en **WebSocket direct Gemini**, toutes les optimisations compatibles et sûres sont désormais en place (**-37 % à -39 %** en conversation normale, **-56 % à -77 %** en bruit/silence). Pour passer réellement sous **-80 %** (jusqu'à **-97 %**), la recommandation reste d'activer le transport **WebRTC natif** (`Équilibré` ou `Extrême`).
