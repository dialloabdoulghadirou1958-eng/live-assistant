# Performances, scalabilité et latence — Oracle Cloud ARM64 (A1.Flex)

Date de vérification : **2026-12-25**  
Sources de référence :
- OCI Always Free Resources : https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm
- OCI Compute Shapes (`VM.Standard.A1.Flex`) : https://docs.oracle.com/en-us/iaas/Content/Compute/References/computeshapes.htm
- Documentation `libopus` (complexité / mémoire) : https://opus-codec.org/docs/
- Câble sous-marin ACE : https://www.submarinecablemap.com/submarine-cable/africa-coast-to-europe-ace

> **Avertissement explicite** : aucun test de charge sur une vraie VM Oracle `VM.Standard.A1.Flex` ni aucun ping réel depuis Orange/MTN Guinée n'a été exécuté depuis ce conteneur (`x86_64`, sans `rustc` ni accès OCI). Tous les chiffres de capacité et de latence ci-dessous sont des **estimations théoriques documentées**.

---

## 1. Hypothèses par session active (passerelle Rust `webrtc-rs` + `libopus` + `tokio-tungstenite`)

- **VM cible Always Free actuelle** : `VM.Standard.A1.Flex` — **2 OCPU ARM64**, **12 Go RAM**, **~2 Gbit/s** réseau, **10 To/mois** egress gratuit.
- **Processus Rust de base** (OS Linux + Tokio + TLS + Axum) : **~300–450 Mo RAM** réservés (avec marge OS large).
- **Coût par session active** :
  - RAM : **`~3,0 – 5,5 Mo`** (PeerConnection `webrtc-rs`, états `libopus` 25 Ko, jitter/ring buffer 0,5–1 Mo, buffers WS/TLS 1–1,5 Mo).
  - CPU : **`~2,3 – 5,2 %`** d'1 OCPU (soit ~1,2–2,6 % des 2 OCPU), dont `libopus` encodeur 24 kHz `complexity=3` (~1,2–2,2 % d'1 OCPU) et décodeur 16 kHz (~0,3–0,6 %).
  - Réseau par utilisateur (calcul exact issu du benchmark, `Opus 16k/40` + `WS VAD eco`) :
    - **50 % silence** : Entrant Oracle = **`142,3 kbps`**, Sortant Oracle = **`113,6 kbps`** (`0,85 Mo/min` = `0,051 Go/h`).
    - **Continue (0 % silence)** : Entrant Oracle = **`279,7 kbps`**, Sortant Oracle = **`206,3 kbps`** (`1,55 Mo/min` = `0,093 Go/h`).

---

## 2. Dimensionnement pour 1, 2, 5, 10, 20 et 50 utilisateurs simultanés (estimation théorique)

| Utilisateurs simultanés | Connexions WebRTC / Gemini | RAM totale est. (avec OS 400 Mo) | CPU est. (% de 2 OCPU) | Entrant (50 % sil.) | Sortant (50 % sil. / continue) | Egress (Go/h, 50 % sil.) | Risque de saturation A1.Flex |
| :---: | :---: | ---: | ---: | ---: | ---: | ---: | --- |
| **1** | 1 / 1 | ~406 Mo | 1–3 % | 0,14 Mbit/s | 0,11 / 0,21 Mbit/s | 0,05 | Nul *(risque idle reclamation si < 20 % 7 j)* |
| **2** | 2 / 2 | ~411 Mo | 2–5 % | 0,28 Mbit/s | 0,23 / 0,41 Mbit/s | 0,10 | Nul *(risque idle reclamation)* |
| **5** | 5 / 5 | ~428 Mo | 6–13 % | 0,71 Mbit/s | 0,57 / 1,03 Mbit/s | 0,26 | Très faible |
| **10** | 10 / 10 | ~455 Mo | 12–26 % | 1,42 Mbit/s | 1,14 / 2,06 Mbit/s | 0,51 | Très faible |
| **20** | 20 / 20 | ~510 Mo | 23–52 % | 2,85 Mbit/s | 2,27 / 4,13 Mbit/s | 1,02 | Faible (pics si tous parlent simultanément) |
| **50** | 50 / 50 | ~675 Mo | **58–130 %** | 7,12 Mbit/s | 5,68 / 10,32 Mbit/s | 2,56 | **Modéré à élevé sur CPU** (à valider par test réel !) |

### Capacité mensuelle du quota **10 To/mois d'egress gratuit**
- **50 % silence (`Opus 16k/40` + `WS VAD eco`)** : **~195 652 heures-utilisateur/mois**.
- **Conversation continue (0 % silence)** : **~107 709 heures-utilisateur/mois**.
- Exemple : **50 utilisateurs actifs 24 h/24** (50 % silence) consomment **`~1,87 To/mois`** (`18,7 %` du quota 10 To). À `8 h/jour`, seulement **`~0,61 To/mois`**.

### Goulet d'étranglement réel
Sur `VM.Standard.A1.Flex` (`2 OCPU / 12 Go`), **la RAM (12 Go) et le réseau (2 Gbit/s, 10 To) ne sont pas les limites** pour 50 utilisateurs. Le premier goulot est le **CPU** (encodage Opus + TLS/DTLS/SRTP + Base64/JSON) — raisonnablement **20 à 30 utilisateurs simultanés** avec marge confortable, et jusqu'à **40–50** en abaissant `complexity` Opus à `1–2` après test de charge réel.

*(Le principal plafond externe reste en réalité le **quota de concurrence de votre clé API Gemini** et non Oracle.)*

---

## 3. Budget de latence aller-retour depuis Conakry (Guinée)

| Segment | Estimation optimiste (4G stable) | Estimation dégradée (4G chargée / 3G) | Remarque |
| --- | ---: | ---: | --- |
| Paquétisation Opus (`ptime=40 ms`) | 40 ms | 40 ms | Fixe (vs 20 ms par défaut). |
| Jitter buffer (client + Oracle) | 40–60 ms | 100–160 ms | Augmente sous gigue cellulaire. |
| **RTT Téléphone ↔ Oracle (`eu-paris-1` / `eu-marseille-1`)** | 100–130 ms | 180–280 ms | Via câble sous-marin **ACE** (ordres de grandeur publics). |
| Conversion Rust (`libopus` + Base64/JSON) | 2–5 ms | 5–10 ms | Négligeable. |
| RTT Oracle (`eu-paris-1`) ↔ Google Gemini | 5–20 ms | 20–40 ms | Interconnexion data centers Europe. |
| **Surcoût pur de la passerelle Oracle** (vs direct Google) | **~15–40 ms** | **~30–80 ms** | Hors temps de réponse interne du modèle Gemini. |

*(En comparant **Arch B** vs **Arch C** à `eu-paris-1`, l'aller-retour supplémentaire est faible, mais la double terminaison jitter-buffer et TCP Oracle↔Google peut accentuer la latence en cas de congestion sur les liens opérateurs.)*

---

## 4. Protocole de test réel recommandé depuis Conakry (avant toute décision)

Ne choisissez **jamais** une région Oracle (`eu-paris-1`, `eu-marseille-1`, `eu-madrid-1`, `eu-frankfurt-1`, `af-casablanca-1`) uniquement sur sa distance sur la carte :

1. **Mesure réseau depuis Orange Guinée et MTN Guinée** (matin, midi, soir sur 3 jours) :
   - `ping -c 50 <ip_region>` (médiane RTT, p95, % perte de paquets).
   - `mtr -r -c 100 <ip_region>` pour vérifier si `af-casablanca-1` est routée directement ou fait un détour par l'Europe.
   - Test **UDP réel** (ex. `iperf3 -u -b 100k -t 60`) pour détecter le bridage UDP, la perte et le jitter opérateur.
   - Test de traversée **CGNAT / pare-feu** (vérifier si WebRTC se connecte en `host` / `srflx` direct ou force `relay` TURN).
2. **Test de charge ARM64 isolé** (sur une VM `A1.Flex` de test) :
   - Lancer 1, 5, 10, 20, 40, 50 sessions synthétiques Opus 16k/40 → loopback WS simulé.
   - Mesurer avec `pidstat` / `perf` / `htop` : RSS réel, CPU % par session, latence p50/p95/p99 de décodage-encodage, et absence de fuite mémoire sur 2 heures.
3. **Mesure data mobile Android réelle** :
   - Comparer `adb shell dumpsys netstats` avant/après un appel de 10 min en mode A (`WS`), mode B (`Oracle`), et mode C (`WebRTC direct Google`).
