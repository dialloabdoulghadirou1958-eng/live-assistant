# Benchmark — Économies de données mobiles (Architectures A / B / C)

Date de vérification : **2026-12-25**

> **Transparence méthodologique**  
> Tous les chiffres ci-dessous proviennent d'un **calcul déterministe reproductible** (script Node.js isolé, exécuté sans modifier le code Flutter) modélisant **RFC 6455**, **RFC 7587**, **RFC 8834** et les formats réels Gemini Live. **Aucune capture Wireshark ni `adb dumpsys netstats` sur appareil Android guinéen réel n'a été exécutée dans ce conteneur.** Les marges d'incertitude terrain (retransmissions radio 3G/4G, IPv6 `+20 o/pkt`, TURN) sont explicitées en section 5.

---

## 1. Hypothèses et formules exactes

- **Audio Gemini `BidiGenerateContent` (WebSocket)** :
  - Montant : PCM 16 bits LE mono **16 kHz** (`32 000 o/s` bruts → Base64 `+33,33 %` → enveloppe JSON `73 o` + en-tête filaire IPv4/TCP/TLS/WS-mask **`77 o/pkt`**).
  - Descendant : PCM 16 bits LE mono **24 kHz** (`48 000 o/s` bruts → Base64 `+33,33 %` → enveloppe JSON `100 o` + en-tête filaire IPv4/TCP/TLS/WS **`73 o/pkt`**).
  - Signal fin de parole : `audioStreamEnd` (`118 o` filaire) + contrôle (`350 o/min`↑ / `4 200 o/min`↓) + handshake (`6,5 Ko`).
- **Audio WebRTC / Opus (téléphone ↔ Oracle en B, téléphone ↔ Google en C)** :
  - En-tête **50 o/pkt** = IPv4 (`20 o`) + UDP (`8 o`) + RTP (`12 o`) + SRTP tag (`10 o`).
  - Silence DTX : **`1 500 bps` moyens**, **`2,5 pkt/s`** (trames SID ~400 ms).
  - RTCP / ICE / STUN keepalive : **`45 o/s`** par direction + DataChannel contrôle (`300 o/min`↑ / `3 800 o/min`↓) + handshake DTLS/ICE/SDP (`18 Ko`).
- **Architectures comparées** :
  - **A0** : WS actuel *sans* VAD (référence historique).
  - **A** : **Situation actuelle optimisée** (`Flutter → WebSocket Balanced VAD → Gemini Live`).
  - **B** : **Passerelle Oracle Rust** (`Flutter → WebRTC/Opus 16 kbps / 40 ms → Oracle Rust → WebSocket VAD eco → Gemini Live`).
  - **C** : **WebRTC direct Google** (`Flutter → WebRTC/Opus → Gemini Live Interactions`).

---

## 2. Matrice Codec Opus (10 min, 50 % silence : 25 % U / 25 % M / 50 % S, trafic **mobile uniquement**)

| Bitrate Opus | `ptime = 20 ms` (50 pkt/s) | `ptime = 40 ms` (25 pkt/s) | `ptime = 60 ms` (16,7 pkt/s) |
| --- | ---: | ---: | ---: |
| **12 kbps** | 1,59 Mo (U=0,78 / D=0,81) | 1,22 Mo (U=0,59 / D=0,63) | **1,09 Mo** (U=0,53 / D=0,56) |
| **16 kbps** | 1,74 Mo (U=0,85 / D=0,89) | **1,37 Mo** (U=0,67 / D=0,70) | 1,24 Mo (U=0,60 / D=0,64) |
| **20 kbps** | 1,89 Mo (U=0,93 / D=0,96) | 1,52 Mo (U=0,74 / D=0,78) | 1,39 Mo (U=0,68 / D=0,71) |
| **24 kbps** | 2,04 Mo (U=1,00 / D=1,04) | 1,67 Mo (U=0,82 / D=0,85) | 1,54 Mo (U=0,75 / D=0,79) |

### Débit filaire réel en parole active (par direction, part des en-têtes RTP/SRTP/UDP/IPv4)
| Bitrate Opus | `20 ms` | `40 ms` | `60 ms` |
| --- | ---: | ---: | ---: |
| 12 kbps | 32,0 kbps (63 % hdr) | 22,0 kbps (45 % hdr) | 18,7 kbps (36 % hdr) |
| 16 kbps | 36,0 kbps (56 % hdr) | **26,0 kbps (38 % hdr)** | 22,7 kbps (29 % hdr) |
| 20 kbps | 40,0 kbps (50 % hdr) | 30,0 kbps (33 % hdr) | 26,7 kbps (25 % hdr) |
| 24 kbps | 44,0 kbps (45 % hdr) | 34,0 kbps (29 % hdr) | 30,7 kbps (22 % hdr) |

**Optimum qualité/données/latence pour la Guinée** : **`16 kbps / 40 ms`** (`-21 %` vs `24k/20ms`, voix large bande `16 kHz` très intelligible, `+20 ms` de paquétisation seulement).

---

## 3. Comparaison complète — 4 scénarios × 4 durées (téléphone, Oracle et global séparés)

### Scénario 1 — Conversation continue (`50 %` U / `50 %` M / `0 %` silence)
| Durée | A0 (sans VAD) | A (`WS Bal`) mob. (U / D) | B (`16k/40`) mob. (Δ vs A / A0) | B Oracle In / Out | B Global (mob.+WS) | C (`16k/40`) direct | C (`24k/20`) direct |
| :---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **1 min** | 4,63 Mo | 3,47 Mo (1,49 / 1,98) | **0,24 Mo** (-93,0 % / -94,8 %) | 2,10 / 1,55 Mo | 3,64 Mo | **0,24 Mo** | 0,38 Mo |
| **10 min** | 46,28 Mo | 34,62 Mo (14,86 / 19,76) | **2,25 Mo** (-93,5 % / -95,1 %) | 20,87 / 15,36 Mo | 36,23 Mo | **2,25 Mo** | 3,60 Mo |
| **30 min** | 138,82 Mo | 103,84 Mo (44,56 / 59,29) | **6,72 Mo** (-93,5 % / -95,2 %) | 62,59 / 46,05 Mo | 108,64 Mo | **6,72 Mo** | 10,77 Mo |
| **60 min** | 277,64 Mo | 207,68 Mo (89,11 / 118,57) | **13,41 Mo** (-93,5 % / -95,2 %) | 125,17 / 92,08 Mo | 217,25 Mo | **13,41 Mo** | 21,51 Mo |

### Scénario 2 — Conversation avec **50 % de silence** (`25 %` U / `25 %` M / `50 %` S)
| Durée | A0 (sans VAD) | A (`WS Bal`) mob. (U / D) | B (`16k/40`) mob. (Δ vs A / A0) | B Oracle In / Out | B Global | C (`16k/40`) | C (`24k/20`) |
| :---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **1 min** | 3,65 Mo | 1,82 Mo (0,83 / 0,99) | **0,15 Mo** (-91,6 % / -95,8 %) | 1,07 / 0,85 Mo | 1,92 Mo | **0,15 Mo** | 0,22 Mo |
| **10 min** | 36,42 Mo | 17,87 Mo (7,96 / 9,90) | **1,37 Mo** (-92,3 % / -96,2 %) | 10,57 / 8,21 Mo | 18,78 Mo | **1,37 Mo** | 2,04 Mo |
| **30 min** | 109,25 Mo | 53,59 Mo (23,88 / 29,71) | **4,07 Mo** (-92,4 % / -96,3 %) | 31,69 / 24,59 Mo | 56,28 Mo | **4,07 Mo** | 6,10 Mo |
| **60 min** | 218,48 Mo | 107,17 Mo (47,76 / 59,41) | **8,13 Mo** (-92,4 % / -96,3 %) | 63,37 / 49,17 Mo | 112,54 Mo | **8,13 Mo** | 12,18 Mo |

### Scénario 3 — Conversation avec **80 % de silence** (`8 %` U / `12 %` M / `80 %` S)
| Durée | A0 (sans VAD) | A (`WS Bal`) mob. (U / D) | B (`16k/40`) mob. (Δ vs A / A0) | B Oracle In / Out | B Global | C (`16k/40`) | C (`24k/20`) |
| :---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **1 min** | 3,14 Mo | 0,75 Mo (0,27 / 0,48) | **0,10 Mo** (-86,6 % / -96,8 %) | 0,52 / 0,31 Mo | 0,83 Mo | **0,10 Mo** | 0,13 Mo |
| **10 min** | 31,29 Mo | 7,33 Mo (2,55 / 4,78) | **0,84 Mo** (-88,5 % / -97,3 %) | 5,14 / 2,88 Mo | 8,02 Mo | **0,84 Mo** | 1,11 Mo |
| **30 min** | 93,86 Mo | 21,98 Mo (7,65 / 14,33) | **2,49 Mo** (-88,7 % / -97,4 %) | 15,41 / 8,61 Mo | 24,02 Mo | **2,49 Mo** | 3,30 Mo |
| **60 min** | 187,72 Mo | 43,95 Mo (15,30 / 28,65) | **4,95 Mo** (-88,7 % / -97,4 %) | 30,81 / 17,21 Mo | 48,02 Mo | **4,95 Mo** | 6,57 Mo |

### Scénario 4 — Utilisateur parle peu et écoute beaucoup (`10 %` U / `70 %` M / `20 %` S)
| Durée | A0 (sans VAD) | A (`WS Bal`) mob. (U / D) | B (`16k/40`) mob. (Δ vs A / A0) | B Oracle In / Out | B Global | C (`16k/40`) | C (`24k/20`) |
| :---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **1 min** | 5,42 Mo | 3,09 Mo (0,32 / 2,77) | **0,21 Mo** (-93,3 % / -96,2 %) | 2,82 / 0,46 Mo | 3,28 Mo | **0,21 Mo** | 0,31 Mo |
| **10 min** | 54,17 Mo | 30,84 Mo (3,19 / 27,65) | **1,90 Mo** (-93,8 % / -96,5 %) | 28,05 / 4,50 Mo | 32,56 Mo | **1,90 Mo** | 2,98 Mo |
| **30 min** | 162,49 Mo | 92,51 Mo (9,56 / 82,95) | **5,66 Mo** (-93,9 % / -96,5 %) | 84,14 / 13,48 Mo | 97,62 Mo | **5,66 Mo** | 8,90 Mo |
| **60 min** | 324,97 Mo | 185,01 Mo (19,12 / 165,89) | **11,30 Mo** (-93,9 % / -96,5 %) | 168,27 / 26,94 Mo | 195,21 Mo | **11,30 Mo** | 17,78 Mo |

---

## 4. Impact financier concret pour un utilisateur en Guinée (50 % silence)

Référence publique des forfaits mensuels Orange/MTN Guinée (vérifiée le 2026-12-25 : ~**1,37 à 2,50 $/Go** selon la taille du pass ; base retenue : **1,50 $/Go**) :

- **10 heures de conversation / mois** :
  - **Arch A (`WS Balanced`)** : **`1,07 Go`** (~**1,61 $**) — et `2,18 Go` (~3,27 $) sans VAD.
  - **Arch B (`Oracle Rust`, Opus 16k/40)** : **`0,08 Go` (81 Mo)** (~**0,12 $**) → **économie de ~0,99 Go (~1,49 $ / -92,4 %)** !
  - **Arch C (`WebRTC direct Google`, Opus 16k/40)** : **`0,08 Go` (81 Mo)** (~**0,12 $**) → **économie strictement identique côté mobile** !

---

## 5. Marges d'incertitude et distinction mobile vs global

- **Trafic global ≠ trafic mobile** : en **Arch B**, le trafic mondial (`téléphone + Oracle ↔ Google`) est **`+4,7 %` à `+9,4 %` supérieur** à l'Arch A (`18,78 Mo` vs `17,87 Mo` à 10 min / 50 % silence). **Cependant**, ce surcoût transite intégralement entre data centers (Oracle ingress gratuit, egress inclus dans les 10 To Always Free) : **il n'annule en rien l'économie sur le forfait mobile de l'utilisateur**.
- **Facteurs pouvant augmenter le trafic réel mobile (+5 % à +20 %)** :
  - **IPv6** (fréquent sur 4G moderne) : `+20 o/pkt` (`50 o → 70 o`), soit `+5 kbps` à `40 ms` / `+10 kbps` à `20 ms`.
  - **Relais TURN** (si l'opérateur bloque l'UDP direct) : `+4 o/pkt` en TURN/UDP (`ChannelData`) ou surcoût TCP/TLS en TURN/TLS 443.
  - **Retransmissions et ICE** : légers surcoûts sur mobilité cellule-à-cellule / signal faible.
- **Qualité audio** : à **`16 kbps` / `40 ms`**, Opus mode `VOIP` offre une excellente intelligibilité ASR et une voix naturelle (supérieure à la téléphonie cellulaire AMR-NB). Descendre à `12 kbps / 60 ms` gagne `0,28 Mo / 10 min` supplémentaires mais dégrade légèrement le timbre et ajoute `+20 ms` de latence.
