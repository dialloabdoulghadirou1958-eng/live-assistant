# Compatibilité officielle — Gemini Live API & Modèles

Date de vérification : **2026-12-25**  
Sources officielles consultées :
- Gemini Live API docs : https://ai.google.dev/gemini-api/docs/live
- Cloud Live API — Send audio/video streams : https://docs.cloud.google.com/gemini/platform/models/live-api/send-audio-video-streams
- Exemples officiels Google : https://github.com/google-gemini/gemini-live-api-examples
- Documentation interne Live Assistant : `lib/services/user_settings.dart`, `lib/services/webrtc/gemini_interaction_service.dart`, `lib/services/live_connect_config.dart`

---

## 1. Deux surfaces API distinctes (**NON interchangeables**)

| Critère | A. `BidiGenerateContent` (Live API WebSocket) | B. Live Interactions API (`v1beta`, WebRTC & WS) |
| --- | --- | --- |
| **Endpoint** | `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent` | `POST /v1beta/interactions` (`store: false`) → `POST /v1beta/interactions/{id}/auth_tokens` → `POST /v1beta/interactions/{id}:webrtc` |
| **Modèles compatibles (vérifiés dans le code & docs)** | **`gemini-4-live`**, `gemini-3.8-live-extended-thinking` *(aussi `gemini-4-live-translate`, `gemini-3.5-transcribe-live`)* | **`gemini-live-1`**, **`gemini-live-duplex-1`** |
| **Transport audio** | **WebSocket JSON + Base64 uniquement** (`permessage-deflate` non négocié par Google, vérifié en direct le 2026-12-24) | **WebRTC natif (UDP/SRTP + Opus)** + DataChannel `"events"` |
| **Format audio** | Entrée : **PCM 16 bits LE mono 16 kHz**<br>Sortie : **PCM 16 bits LE mono 24 kHz** | Négocié par SDP (Opus mono, **12–36 kbps**, DTX, FEC, `ptime` 20/40/60 ms) |
| **Opus / RTP direct vers Google ?** | **NON** (exige une passerelle de transcodage comme Arch B si l'on veut Opus côté mobile) | **OUI (natif)** — aucune passerelle média nécessaire ! |
| **Jetons éphémères** | `POST /v1beta/auth_tokens` (`?access_token=...`, fenêtre d'ouverture courte ~1 min) | `POST /v1beta/interactions/{id}/auth_tokens` (lié à une interaction précise, révocable) |
| **Durée de session / contexte** | Session continue typique **~10 min** (puis `GoAway` / reconnexion via `sessionResumption`), fenêtre de contexte ~130k tokens (~15 min audio seul sans compression) | Soumise aux limites du modèle / `interaction.id` ; `store: false` obligatoire |
| **Modèle de facturation** | Facturation au token audio entrée/sortie + texte *(selon grille développeur ; ex. ordre de grandeur typique `$3/1M` in, `$12/1M` out selon modèle)* | `gemini-live-duplex-1` : **`$0,09/min` (`$0,0015/s`)** audio seul + tokens de réflexion/outils éventuels (minimum 15 s sur WebRTC si aucune conversation) |

> **Important** : `gemini-4-live` et `gemini-live-1` / `gemini-live-duplex-1` **ne sont pas interchangeables**. Le choix du transport (Arch B vs Arch C) dépend donc directement du **modèle cible** de Live Assistant :
> - `gemini-4-live` (raisonnement `thinkingLevel`, WebSocket uniquement) ⇒ pour économiser ~92 % de data mobile, il faut soit accepter le surcoût WS (`~1,07 Go / 10 h`), soit déployer **Arch B (passerelle Oracle Rust)**.
> - `gemini-live-1` / `gemini-live-duplex-1` ⇒ **Arch C (WebRTC direct Google)** fonctionne **déjà** dans Live Assistant (`lib/services/webrtc/`), sans aucun transcodeur !

---

## 2. Sécurité des clés API (point crucial pour distribution publique)

- Le code actuel de Live Assistant dispose d'un `LocalGeminiBackend` (clé stockée dans `flutter_secure_storage` sur l'appareil, conçu pour usage **personnel**).
- Comme l'avertit déjà `lib/services/webrtc/local_gemini_backend.dart`, un APK distribué publiquement ne doit **jamais** embarquer de clé Gemini permanente.
- En mode **multi-utilisateurs / public** :
  - **Arch C** n'a besoin que d'un **micro-backend HTTPS de signalisation/jetons** (`POST /api/live/session` → crée l'interaction et mint un jeton éphémère, **aucun flux audio** ne passe par ce serveur !). Ce broker tient largement sur une `VM.Standard.E2.1.Micro` Always Free ou un Cloud Run gratuit.
  - **Arch B** garde également la clé Gemini strictement côté serveur Oracle, mais relaye et transcode **tout l'audio**.

---

## 3. Points impossibles à vérifier sans clé API de production

- Les quotas exacts de concurrence (`RPM` / sessions simultanées) attribués à un compte donné sur `gemini-4-live` vs `gemini-live-1` / `gemini-live-duplex-1`.
- La facturation précise de `gemini-4-live` par rapport à `gemini-live-duplex-1` sur un mois réel d'utilisation guinéenne.
- La qualité subjective comparative en français (et accents ouest-africains) entre `gemini-4-live` et `gemini-live-1` / `gemini-live-duplex-1`.
