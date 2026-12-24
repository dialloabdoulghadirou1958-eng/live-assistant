# Résultats — WebSocket Next-Gen (Live Assistant)

Date : 2026-12-24

> **Transparence méthodologique**  
> - Les tests **RFC 7692 (`permessage-deflate`)** ont été **exécutés réellement** via `node:zlib` (`deflateRawSync` et `createDeflateRaw` avec `Z_SYNC_FLUSH` et suppression du suffixe `0x00 0x00 0xff 0xff`).  
> - Les tableaux de paquétisation (**20/40/60/100/200 ms**) et comparatifs (**A/B/C/D/E**) sont des calculs déterministes exacts basés sur **RFC 6455**, **RFC 7587**, **RFC 8834** et la simulation VAD équilibrée de Live Assistant (`10 min` normale : parole utilisateur `192 s` / transmis VAD `244,4 s` / parole modèle `264 s`).  
> - Les tests Opus utilisent un **proxy haute entropie** (`crypto.randomBytes`) car `libopus` n'est pas installé dans ce conteneur.  
> - **`flutter analyze`** a été **exécuté réellement** avec Flutter `stable` (`No issues found!`).  
> - **`WsBinaryFrameCodec` + `WsSequenceTracker`** ont été **exécutés réellement** sur le **Dart VM `3.14.4`**.  
> - **`flutter test`** échoue dans ce conteneur uniquement à cause du hook de compilation natif Linux de `flutter_soloud-5.6.1` (`No compiler configured on host 'linux_x64'`). Les mesures réseau réelles avec `GEMINI_API_KEY` et Wireshark/appareil Android restent **non exécutées**.

---

## 1. Benchmark réel `permessage-deflate` (RFC 7692, niveau 6)

| Charge utile testée | Brut (o) | RFC 7692 (o) | Variation | CPU moyen / frame (Node.js) | Décision |
| --- | ---: | ---: | ---: | ---: | --- |
| JSON `setup` (1×) | 440 | 272 | **-38,2 %** | 93,4 µs | Utile |
| JSON `text` turn | 98 | 85 | **-13,3 %** | 43,2 µs | Utile |
| JSON `audioStreamEnd` | 41 | 43 | **+4,9 %** | 61,2 µs | **Ignorer (< 64 o)** |
| JSON `transcript` | 130 | 103 | **-20,8 %** | 24,3 µs | Utile |
| JSON+Base64 PCM silence (100 ms) | 4 341 | 2 603 | **-40,0 %** | 73,6 µs | Fort gain |
| JSON+Base64 PCM parole (100 ms) | 4 341 | 3 245 | **-25,2 %** | 70,7 µs | Fort gain (annule Base64) |
| JSON+Base64 PCM bruité (100 ms) | 4 341 | 3 269 | **-24,7 %** | 64,8 µs | Fort gain |
| PCM binaire brut silence (100 ms) | 3 200 | 2 099 | **-34,4 %** | 90,8 µs | Modéré (mieux via VAD) |
| PCM binaire brut parole (100 ms) | 3 200 | 3 006 | **-6,1 %** | 53,3 µs | Faible |
| PCM binaire brut bruité (100 ms) | 3 200 | 3 036 | **-5,1 %** | 51,0 µs | Faible |
| Proxy entropie Opus (20 ms, 24 kbps) | 60 | 66 | **+10,0 %** | 50,8 µs | **Ne jamais compresser** |
| Proxy entropie Opus (40 ms, 24 kbps) | 120 | 126 | **+5,0 %** | 30,0 µs | **Ne jamais compresser** |

### Fenêtre glissante `context_takeover` vs `no_context_takeover` (20 frames × 100 ms parole)
- **JSON+Base64 (`86 820 o`)** :
  - `no_context_takeover` (lvl 6) : `63 360 o` (**`-27,0 %`**)
  - `context_takeover` (lvl 6, fenêtre 32 Ko) : `61 735 o` (**`-28,9 %`**, inférieur au PCM brut `64 000 o`)
  - `context_takeover` (lvl 4, fenêtre 2 Ko, faible RAM mobile) : `63 327 o` (**`-27,1 %`**)
- **PCM binaire brut (`64 000 o`)** : `context_takeover` (lvl 6) → `57 860 o` (**`-9,6 %`**).

> ⚠️ **Nuance cruciale** : ces gains sur `JSON+Base64` ne s'appliquent que si le serveur distant accepte effectivement `permessage-deflate` lors du handshake HTTP Upgrade. Sur `generativelanguage.googleapis.com`, cette négociation n'a pas pu être testée sans `GEMINI_API_KEY` et certains proxies peuvent l'ignorer ou la refuser.

---

## 2. Comparaison de paquétisation : 20, 40, 60, 100 et 200 ms (parole active, IPv4)

| Durée | Paquets/s | A. WS JSON+B64 (kbps) | B. WS Binaire PCM +14 o (kbps) | C. WS Opus 24k +14 o (kbps) | D. WebRTC Opus 24k (kbps) | Latence ajoutée |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 20 ms | 50,0 | 422,0 | 297,2 | 64,4 | 44,0 | +20 ms |
| 40 ms | 25,0 | 381,4 | 276,6 | **44,6** | **34,0** | +40 ms |
| 60 ms | 16,7 | 367,9 | 269,7 | 37,7 | 30,7 | +60 ms |
| 100 ms | 10,0 | **357,4** | **264,2** | 32,2 | 28,0 | +100 ms |
| 200 ms | 5,0 | 349,4 | 260,1 | 28,1 | 26,0 | +200 ms |

### Valeurs recommandées
- **WebSocket direct Gemini (A)** : **`100 ms`** par défaut (`Équilibré` et `Qualité`). Le mode **`200 ms`** (`-8,0 kbps`, soit `-2,2 %`) est réservé au régime établi `Économie` ; l'attaque vocale (`isOnset`) et le barge-in contournent désormais ce batch et partent immédiatement à `100 ms`.
- **WebSocket Opus passerelle (C)** : **`40 ms`** (`44,6 kbps`) offre le meilleur compromis latence/overhead mobile (`-30,7 %` vs `20 ms`).
- **WebRTC natif (D)** : **`20 ms`** (`Équilibré` / `Qualité`) ou **`40 ms`** (`Économie`).

---

## 3. Benchmark comparatif global — 10 min normale (IPv4)

> Scénario identique pour toutes les architectures : `600 s`, parole utilisateur `192 s` (transmis VAD WS `244,4 s`), parole modèle `264 s`, silence restant.

| Architecture | Upload (Mo) | Download (Mo) | Total (Mo) | Débit moyen (Mo/min) | Écart vs A |
| --- | ---: | ---: | ---: | ---: | ---: |
| **A.** WS actuel optimisé (100 ms, Gemini direct, JSON+B64, VAD + `audioStreamEnd`) | 10,41 | 16,66 | **27,08** | 2,71 | référence |
| **B.** WS Binaire PCM (100 ms, Phone ↔ Passerelle, en-tête 14 o) | 7,70 | 12,34 | **20,04** | 2,00 | **-26,0 %** |
| **C1.** WS Binaire Opus 24k (20 ms, DTX, Phone ↔ Passerelle) | 1,58 | 2,07 | **3,64** | 0,36 | **-86,6 %** |
| **C2.** WS Binaire Opus 24k (40 ms, DTX, Phone ↔ Passerelle) | 1,12 | 1,47 | **2,59** | 0,26 | **-90,4 %** |
| **C3.** WS Binaire Opus 24k (60 ms, DTX, Phone ↔ Passerelle) | 0,96 | 1,26 | **2,22** | 0,22 | **-91,8 %** |
| **D.** **WebRTC natif Opus 24k (20 ms, DTX, Gemini direct)** | 1,06 | 1,43 | **2,49** | 0,25 | **-90,8 %** |
| **E.** Passerelle WebRTC (tel↔srv) + WS/PCM (srv↔Gemini) — **TOTAL** | 11,47 | 18,10 | **29,57** | 2,96 | **+9,2 %** |

### Bilan économique de la passerelle (architecture E)
- **Trafic téléphone (forfait mobile utilisateur)** : `2,49 Mo` (**`-90,8 %`** vs A direct).
- **Trafic backend ↔ Gemini** : `27,08 Mo` (inchangé côté serveur).
- **Trafic total infrastructure** : `29,57 Mo` (**`+9,2 %`** au global) + coût VM/Cloud Run + CPU/RAM par session (transcodage Opus ↔ PCM mono ≈ quelques % d'un vCPU, ~5–15 Mo RAM/session selon implémentation native) + latence ajoutée estimée (**+20 à +80 ms** aller-retour).
- **Downlink Gemini WS** : `12,08 Mo` PCM 24 kHz → `16,11 Mo` Base64 (`+33,33 %`) → `16,66 Mo` filaire.

---

## 4. Vérifications exécutées dans ce conteneur

| Vérification | Résultat |
| --- | --- |
| `flutter --no-version-check analyze` (après ajouts) | **`No issues found! (ran in 12.4s)`** (exit `0`) |
| Test Dart VM `3.14.4` : `WsBinaryFrameCodec` + `WsSequenceTracker` | **`PASS`** (exit `0`, bug de test `ByteBuffer` wrapper identity intercepté et corrigé dans `test/ws_nextgen_test.dart`) |
| `flutter test` complet | Non exécuté jusqu'au bout : bloqué par le hook natif Linux `flutter_soloud-5.6.1` (`No compiler configured on host 'linux_x64'`) |
| Test réseau live (`GEMINI_API_KEY` + `adb dumpsys netstats` / Wireshark) | Non exécuté (aucune clé API ni appareil physique) |
