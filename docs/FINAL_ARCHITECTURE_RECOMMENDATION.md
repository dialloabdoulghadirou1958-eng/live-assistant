# Recommandation finale d'architecture — Live Assistant (Guinée)

Date de vérification : **2026-12-25**

---

## 1. Tableau comparatif final (scénario de référence : 50 % silence, `25 %` U / `25 %` M / `50 %` S)

| Critère | **A. WebSocket actuel** (`Balanced` VAD, `gemini-4-live`) | **B. Oracle Rust Bridge** (`Opus 16k/40` + `WS eco`, `gemini-4-live`) | **C. WebRTC direct Google** (`Opus 16k/40`, `gemini-live-1` / `duplex-1`) |
| --- | --- | --- | --- |
| **Données mobiles / 10 min** *(simulé)* | 17,87 Mo *(36,42 Mo sans VAD)* | **1,37 Mo** (`-92,3 %` vs A) | **1,37 Mo** (`-92,3 %` vs A) |
| **Données mobiles / 30 min** *(simulé)* | 53,59 Mo *(109,25 Mo sans VAD)* | **4,07 Mo** (`-92,4 %` vs A) | **4,07 Mo** (`-92,4 %` vs A) |
| **Trafic global / 10 min** *(mob. + DC)* | 17,87 Mo | 18,78 Mo (`+5,1 %` vs A) | **1,37 Mo (`-92,3 %` vs A)** |
| **RAM serveur** | 0 Mo (direct) | ~400 Mo base + **~3–5,5 Mo/session** | ~30–80 Mo (micro-broker jetons seul) |
| **CPU serveur** | 0 % | **~2,3–5,2 %** d'1 OCPU/session (transcodage) | < 0,1 % (aucun média) |
| **Latence (Conakry, est.)** | Moyenne (TCP *HoL blocking* sous perte) | +15 à +80 ms vs direct (double hop + 40 ms `ptime`) | **Meilleure** (UDP/SRTP direct, sans relais) |
| **Qualité audio** | Excellente (PCM natif) | Très bonne (Opus 16 kbps `VOIP` + FEC) | Très bonne à excellente (Opus natif + ABR) |
| **Complexité infra** | Faible | **Élevée** (Rust, `webrtc-rs`, ICE/UDP, OPS, idle A1) | **Faible à moyenne** (micro-broker HTTPS déjà abstrait dans `RemoteGeminiBackend`) |
| **Coût mensuel infra** | **0 $** | **0 $** *(dans Always Free 2 OCPU / 12 Go / 10 To ; risque capacité/PAYG)* | **0 $** *(micro-broker gratuit ; seule l'API Google est facturée)* |
| **Fiabilité** | Dépend du réseau TCP mobile | Moyenne (VM unique 1 AD, idle reclaim Free Tier) | **Élevée** (infra Google directe + UDP/SRTP résilient) |

*(Marges d'incertitude : ±10–20 % sur mobile réel selon IPv6 `+20 o/pkt`, retransmissions radio et éventuel relais TURN. Coût Google Gemini hors infra — voir `docs/GEMINI_LIVE_COMPATIBILITY.md`.)*

---

## 2. Réponses claires aux 8 questions de la mission

1. **Oracle Always Free peut-il héberger cette passerelle gratuitement et durablement ?**  
   **Oui, techniquement**, grâce à `VM.Standard.A1.Flex` (**2 OCPU / 12 Go RAM** — et non plus 4 / 24 — et **10 To/mois d'egress gratuit**). **Mais avec 3 risques opérationnels** : (a) manque de capacité `Out of host capacity` hors PAYG, (b) récupération des instances inactives après 7 jours (`< 20 %` CPU, réseau et RAM), et (c) acceptation réelle des cartes bancaires guinéennes à vérifier.

2. **Rust est-il suffisamment efficace sur ARM64 ?**  
   **Oui.** Une pile pure Rust **`webrtc-rs` (`rtc` Sans-I/O v0.21+) + `libopus` (16 kHz↑ / 24 kHz↓ sans rééchantillonnage) + `tokio-tungstenite`** est idéale sur ARM64 (`~3–5,5 Mo RAM` et `~2,3–5,2 %` d'1 OCPU par session, estimations théoriques à confirmer par test de charge réel).

3. **La passerelle permet-elle une économie réelle et significative de données mobiles ?**  
   **OUI, massive** : division du trafic mobile par **13× à 26×** par rapport au WebSocket actuel (`-88,5 %` à `-93,9 %` vs `WS Balanced`, et **`-95,1 %` à `-97,4 %`** vs `WS` sans VAD).

4. **Combien de données un utilisateur économiserait-il sur 10, 30 et 60 minutes ?** *(50 % silence, `Opus 16 kbps / 40 ms`)*
   - **10 min** : `17,87 Mo → 1,37 Mo` (**économie : `16,50 Mo` / `-92,3 %`**).
   - **30 min** : `53,59 Mo → 4,07 Mo` (**économie : `49,52 Mo` / `-92,4 %`**).
   - **60 min** : `107,17 Mo → 8,13 Mo` (**économie : `99,04 Mo` / `-92,4 %`**).
   - *Sur 10 h/mois (réf. ~1,50 $/Go en Guinée)* : `1,07 Go (~1,61 $) → 0,08 Go (~0,12 $)`, soit **~1,49 $ économisé par tranche de 10 h**.

5. **Combien d'utilisateurs simultanés peut-on raisonnablement viser sur `A1.Flex` (`2 OCPU / 12 Go`) ?**  
   **~20 à 30 utilisateurs simultanés** avec marge CPU confortable (**jusqu'à 40–50** en baissant la complexité Opus après test réel). L'egress gratuit de `10 To/mois` couvre **~195 000 heures-utilisateur/mois** (50 % silence) — ce n'est pas le goulot d'étranglement.

6. **Le trafic supplémentaire Oracle → Google annule-t-il une partie des économies ?**  
   **Non côté utilisateur.** Il augmente le **trafic global** de `+5,1 %` à `+9,4 %`, mais ce flux circule **entre data centers** (ingress Oracle gratuit, egress inclus dans les 10 To Always Free) : le forfait mobile de l'utilisateur bénéficie de **100 %** de l'économie.

7. **Le WebRTC direct Google est-il une meilleure solution ?**  
   **OUI — nettement supérieure sur tous les plans techniques** (même économie mobile exacte **`1,37 Mo / 10 min`**, latence plus basse, pas de VM média, pas de transcodage, pas de trafic global redondant, meilleure fiabilité), **à la seule condition** d'utiliser un modèle compatible Live Interactions API (**`gemini-live-1` ou `gemini-live-duplex-1`**) et d'accepter sa tarification dédiée.

8. **Quelle architecture recommander finalement pour Live Assistant (Guinée) ?**

   **Stratégie recommandée en 2 niveaux (sans complexité inutile)** :
   - **Priorité #1 (Recommandée)** : **Architecture C — WebRTC direct Google** (`gemini-live-1` / `gemini-live-duplex-1`, profil `Économie` **`16 kbps / 40 ms`**, DTX + FEC) + **simple micro-backend de jetons éphémères** (hébergeable gratuitement sur Oracle `E2.1.Micro` ou Cloud Run, zéro média relayé). C'est la meilleure combinaison **économie mobile maximale / latence minimale / fiabilité / simplicité**.
   - **Plan B ciblé (uniquement si `gemini-4-live` reste indispensable)** : **Architecture B — Passerelle Oracle Always Free Rust** (`eu-paris-1` ou `eu-marseille-1`, validée d'abord par le protocole de ping/UDP depuis Orange et MTN Guinée). Elle se justifie **uniquement** pour débloquer `gemini-4-live` à `-92 %` de consommation mobile pour les utilisateurs guinéens.
   - **Avant de déployer quoi que ce soit** : valider (1) l'inscription Oracle depuis la Guinée, (2) les mesures réelles RTT/perte/UDP Conakry → `eu-paris-1` / `eu-marseille-1` / `af-casablanca-1`, et (3) une comparaison qualité/prix réelle entre `gemini-live-1` / `gemini-live-duplex-1` et `gemini-4-live` sur des appels en français.

---

## 3. Sources officielles principales (vérifiées le 2026-12-25)

- Oracle Cloud Free Tier : https://www.oracle.com/cloud/free/
- Oracle Always Free Resources : https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm
- Oracle Compute Shapes : https://docs.oracle.com/en-us/iaas/Content/Compute/References/computeshapes.htm
- Gemini Live API : https://ai.google.dev/gemini-api/docs/live
- Cloud Live API Streams : https://docs.cloud.google.com/gemini/platform/models/live-api/send-audio-video-streams
- Google Gemini Live Examples : https://github.com/google-gemini/gemini-live-api-examples
- `webrtc-rs` / `rtc` : https://github.com/webrtc-rs/webrtc · https://github.com/webrtc-rs/rtc
- `libopus` : https://opus-codec.org/docs/
- ACE Submarine Cable : https://www.submarinecablemap.com/submarine-cable/africa-coast-to-europe-ace
