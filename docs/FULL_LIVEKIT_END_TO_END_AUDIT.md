# Audit complet bout-en-bout LiveKit — Live Assistant

**Date de l'audit** : 26 décembre 2026  
**Périmètre** : reprise après redémarrage de l'environnement, restauration de la CLI LiveKit, inspection des secrets (présence uniquement), vérification de l'agent déployé sur LiveKit Cloud, tests réels de dispatch pour `gemini-4-live` et `gemini-3.8-live`, serveur de jetons Node.js, aperçu Web Flutter et diagnostic réseau/audio.

---

## 1. Environnement et outils vérifiés

| Élément | Valeur observée |
|---|---|
| Système | `Linux localhost 4.19.0-gvisor #1 SMP x86_64` (conteneur gVisor) |
| Utilisateur / répertoire | `appuser` / `/app/applet` |
| Ressources | `4,0 Go` RAM (`3,7 Go` dispo), `504 Go` disque dispo |
| Flutter / Dart | `3.50.4` (`stable`, rév. `fd84ba6db8`, 2026-12-18) / Dart `3.14.4` (`/home/appuser/flutter/bin/flutter`) |
| Python | `python3` `3.11.2` (`python`, `pip`, `pip3`, `uv` absents) |
| Node.js / npm | `v22.24.0` / `10.9.9` |
| Git | `2.34.1` (**le workspace n'est pas un dépôt Git** : `fatal: not a git repository`) |
| CLI LiveKit (`lk`) | Restaurée en `3.0.2` dans `/home/appuser/.local/bin/lk` depuis `https://get.livekit.io/cli` |
| Outils absents | `docker`, `uv`, `pip`, `clang`, `adb`, `java`, `gradle`, Android SDK |

---

## 2. Disponibilité sécurisée des secrets (aucune valeur affichée)

| Emplacement | Variable | État | Détail non sensible |
|---|---|---|---|
| Shell `run_command` | `LIVEKIT_URL` / `LIVEKIT_API_KEY` / `LIVEKIT_API_SECRET` | Absentes | Non exposées au shell interactif |
| Shell `run_command` | `GOOGLE_API_KEY` / `GEMINI_API_KEY` | Absentes | Non exposées au shell interactif |
| Processus serveur `node serve-flutter.mjs` (PID `1415`) | `LIVEKIT_URL` | **Présente** (43 car.) | `wss://live-assistant-lb3kx7yo.livekit.cloud` |
| Processus serveur `node serve-flutter.mjs` (PID `1415`) | `LIVEKIT_API_KEY` | **Présente** (15 car.) | Injectée par l'environnement AI Studio |
| Processus serveur `node serve-flutter.mjs` (PID `1415`) | `LIVEKIT_API_SECRET` | **Présente** (43 car.) | Injectée par l'environnement AI Studio |
| Processus serveur `node serve-flutter.mjs` (PID `1415`) | `GEMINI_API_KEY` / `GOOGLE_API_KEY` | Absentes | Le mode proxy WebSocket direct est donc non configuré (`/api/live/status` retourne `configured: false, livekitConfigured: true`) |
| LiveKit Cloud (agent `CA_fvdMCSAAMbN9`) | `GOOGLE_API_KEY` | **Présente** | Créée et mise à jour `2026-12-25T19:59:50Z` (confirmée via `lk agent secrets livekit_agent`) |
| Disque local | `.env` | Absent | Seuls `.env.example` et `livekit_agent/.env.example` sont présents |

**Scan statique des secrets** : aucune clé API littérale trouvée dans `lib/`, `web/`, `android/`, `livekit_agent/src/`, `livekit_agent/agent.py`, `serve-flutter.mjs`, `livekit_token_helper.mjs`.

---

## 3. Projet LiveKit Cloud et agent déployé

Authentification effectuée en mémoire avec `LIVEKIT_LEGACY_AUTH=1` sans écrire de secret sur disque et sans demander `lk cloud auth` :

- **Projet cible** : `Live Assistant` — sous-domaine `live-assistant-lb3kx7yo` (`p_15guy0k2hym`), URL `wss://live-assistant-lb3kx7yo.livekit.cloud`.
- **Agent existant** (aucun second agent créé, aucun redéploiement effectué) :
  - ID : `CA_fvdMCSAAMbN9`
  - Nom de dispatch : `live-assistant-gemini`
  - Région : `us-east` (`US East B` observé lors du dispatch)
  - Déploiement : `production`
  - Version active : `zCPCXD7WycVJ` (`Available`, déployée `2026-12-25T19:53:57Z`)
  - Version précédente échouée : `s6d4RAb8wFQD` (`Failed`, `2026-12-25T19:52:17Z`)
- **Cycle de veille/réveil vérifié réellement** :
  - État initial : `Sleeping` (`0 / 1 / 1`, dernière observation `2026-12-26T00:53:21Z`).
  - Après dispatch réel : `Running` (`191m / 2` CPU, `1,4 / 4 Go` mémoire, `1 / 1 / 1` réplica, observé `2026-12-26T13:28:19Z`).
- **Dépendances réelles dans l'image déployée** (lues dans `lk agent logs --log-type build livekit_agent`) :
  - `livekit==1.3.0`, `livekit-agents==1.9.7`, `livekit-plugins-google==1.9.7`, `google-genai==3.12.0`
  - `livekit-api==2.1.0`, `livekit-protocol==2.1.0`, `livekit-local-inference==0.3.2`, `python-dotenv==1.2.4`
  - `google-api-core==2.46.2`, `google-auth==2.63.7`, `google-cloud-speech==2.41.0`, `google-cloud-texttospeech==2.38.0`
- **Avertissement de build** : `python agent.py download-files` est déprécié depuis `livekit-agents 1.5.10` (utiliser `uv run -m livekit.agents download-files`). De plus, `livekit_agent/uv.lock` est absent localement (le build n'est pas verrouillé de façon reproductible).
- **Nettoyage** : toutes les rooms d'audit ont été supprimées (`lk room list` vérifié vide).

---

## 4. Serveur de jetons (`/api/livekit/token`) et endpoints publics

### Tests locaux (`http://localhost:3000`)

- `GET /api/live/status` → HTTP `200`, `{"configured":false,"livekitConfigured":true,"mode":"server"}`.
- `POST /api/livekit/token` (`model: "gemini-4-live"`) → HTTP `200`, JWT `HS256` valide (`ttl_seconds: 3600`, `iss` présent 15 car., droits `roomJoin/canPublish/canSubscribe/canPublishData` limités à une room unique, `roomConfig.agents[0]` contenant `agentName: "live-assistant-gemini"` et métadonnées sanitisées).
- `POST /api/livekit/token` (`model: "gemini-3.8-live"`) → HTTP `200`, structure identique.
- `POST /api/livekit/token` (`model: "gemini-live-1"`) → HTTP `400`, rejet strict sans fallback.

### Tests des URLs externes (pour Android)

| URL testée | Résultat | Impact |
|---|---|---|
| `https://ais-pre-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app/` | **HTTP `404`** | URL publique de production non active |
| `https://ais-pre-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app/api/live/status` | **HTTP `404`** | Endpoint de jetons inaccessible à Android |
| `https://ais-dev-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app/api/live/status` | **HTTP `302`** | Protégé par l'authentification nginx AI Studio (inutilisable par une app Android) |

### Sécurité du serveur de jetons (`serve-flutter.mjs` + `livekit_token_helper.mjs`)

- **Points solides** : liste blanche stricte (`gemini-4-live`, `gemini-3.8-live`), regex stricte sur `room_name` / `participant_identity` / `agent_name`, plafond de `16 000` caractères sur `instructions`, corps JSON limité à `64 Kio`, signature `HS256` côté serveur, aucun secret renvoyé au client.
- **Manques à combler avant mise en production publique** :
  1. **Aucune authentification utilisateur** ni **limitation de débit (rate limiting)** sur `POST /api/livekit/token`.
  2. `isOriginAllowed(req)` (`serve-flutter.mjs:76-93`) autorise toute requête sans en-tête `Origin` (nécessaire pour Android/curl, donc à associer à un jeton applicatif ou App Check en production).
  3. **Absence d'endpoint HTTPS public opérationnel** tant que l'application n'est pas publiée ou qu'un serveur de jetons dédié n'est pas déployé.

---

## 5. Tests réels de signalisation et d'agent déployé

1. **Signalisation client Chromium → LiveKit Cloud SFU** (via `playwright-cli`) :
   - **RÉUSSI** : connexion WSS vers `wss://live-assistant-lb3kx7yo.*.production.livekit.cloud/rtc/v1` (LiveKit Server `edition: 1`, `version: 1.14.0`, `protocol: 20`, `agentProtocol: 2`).
   - La room `audit-e2e-gemini-4-live-my4gevjn` (`RM_XupncfuVHg2L`) a réveillé l'agent `CA_fvdMCSAAMbN9` (`CAW_o2C4fu8Mzo3c`, région `US East B`).
2. **Média WebRTC client Chromium ↔ SFU dans ce conteneur gVisor** :
   - **ÉCHEC environnemental (`NON TESTABLE` en média bout-en-bout)** : `could not establish pc connection`, y compris avec `iceTransportPolicy: 'relay'`. Le sandbox gVisor bloque UDP STUN (`stun.l.google.com:19302` timeout) et TCP `7881` (`161.115.179.1:7881` timeout), même si TCP `443` vers `live-assistant-lb3kx7yo.livekit.cloud` (19 ms) et `live-assistant-lb3kx7yo.turn.livekit.cloud` (8 ms) répond.
3. **Dispatch direct `lk dispatch create` vers `CA_fvdMCSAAMbN9`** :
   - **`gemini-4-live`** : connecté à Gemini Realtime API en **~997 ms** (run 1) et **~975 ms** (run 2).
   - **`gemini-3.8-live`** : connecté à Gemini Realtime API en **~1 176 ms**.
   - **`gemini-live-1` (invalide)** : rejeté proprement avec `ModelConfigError` (`process exiting`), **zéro fallback**.

---

## 6. Vérifications automatisées et limites

| Vérification | Résultat |
|---|---|
| `flutter analyze --no-pub` | Exécuté (voir résultat final ci-après) |
| `flutter build web --release --no-pub --no-wasm-dry-run` | `✓ Built build/web` (`52,3 s`, `main.dart.js` `3,75 Mo`, MaterialIcons tree-shakés 99,6 %) |
| Aperçu Chromium headless (`1440×900` et `390×844`) | Loader retiré, 0 erreur console, 1 avertissement mineur de préchargement `canvaskit/canvaskit.wasm` vs `canvaskit/chromium/canvaskit.wasm` |
| `python3 -m unittest discover -s livekit_agent/tests -p "test_*.py" -v` | **14/14 OK** (`0,008 s`) |
| `node --test test/livekit_token_helper.test.mjs` | **5/5 PASS** (`114 ms`) |
| `flutter test` | **NON TESTABLE** dans ce conteneur (`clang` absent, requis par le hook natif Linux `flutter_soloud`) |
| Compilation APK/AAB Android & test mobile réel (`adb`) | **NON TESTABLE** (`java`, `gradle`, Android SDK et `adb` absents) |
| Quotas LiveKit & Gemini consommés (exacts) | Non exposés par la CLI API-key (`lk` sans session cloud utilisateur) ni par l'API Developer dans ce conteneur ; seuls 4 dispatches courts de test ont eu lieu et toutes les rooms ont été supprimées |

---

## 7. Anomalies constatées et écarts de code

1. **Transport par défaut** dans `UserSettings` : `LiveTransportMode.websocket` (et non `livekit`).
2. **Collision SDP Opus payload type 111** observée dans les logs réels de l'agent déployé (détails dans `docs/WEBRTC_NETWORK_AUDIT.md`).
3. **Pic de charge cold-start** du worker LiveKit (`load: 0.87 > threshold: 0.7`, revenu à `0.628` en ~1,5 s).
4. **Erreur bénigne de fermeture** `RuntimeError: room session transport is closed` dans `remote_session.py:528` après `CloseReason.JOB_SHUTDOWN`.
5. **Absence d'endpoint HTTPS public** pour Android (`ais-pre-...` en 404, `ais-dev-...` en 302).
6. **Absence de statistiques ICE `candidate-pair`** dans `FlutterLiveKitRoomEngine.collectRtpStats()`.
7. **Unité affichée vs calculée** dans `BandwidthMeter` (`formatTotal`/`formatPerMinute` divisent par `1024` mais affichent `Ko`/`Mo`).
8. **Ajout diagnostique réalisé** : bridge natif Android `TrafficStats` (`live_assistant/network_stats` dans `MainActivity.kt` + `lib/services/platform_network_stats.dart`), prêt pour les mesures sur téléphone réel.

---

## Mise à jour — Finalisation technique (26 décembre 2026)

- **Serveur de jetons durci** (`serve-flutter.mjs` + `livekit_token_helper.mjs` + `Dockerfile.token-server`) : fail-closed `503` en `NODE_ENV=production` sans secret auth, authentification `Authorization: Bearer` (`401`), rate limiting glissant (`429` + `Retry-After`), TTL JWT borné (`900 s` défaut / `1800 s` max), CORS strict sans `*` (`403`), `/healthz` (`200`). Voir `docs/PRODUCTION_DEPLOYMENT_STATUS.md` et `docs/TOKEN_SERVER_SECURITY_AUDIT.md`.
- **Transport par défaut corrigé** : `UserSettings`, `GeminiDiagnostics` et `GeminiDiagnosticsSnapshot.empty` démarrent désormais en `LiveTransportMode.livekit` sans écraser les préférences explicites existantes. Voir `docs/WEBRTC_DEFAULT_TRANSPORT_VALIDATION.md`.
- **Unités corrigées** : `BandwidthMeter` unifié en SI décimal (`B`, `KB`, `MB`, base `1000`) avec helper IEC binaire explicite (`KiB`, `MiB`, base `1024`) + `MB/h` et ligne `OS TrafficStats (UID)` dans le panneau développeur repliable.
- **Synthèse finale** : voir `docs/FINAL_PRODUCTION_READINESS.md`.
