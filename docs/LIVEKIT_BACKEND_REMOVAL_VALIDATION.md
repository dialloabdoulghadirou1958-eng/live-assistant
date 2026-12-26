# Validation du retrait de la dépendance backend Node.js côté Flutter LiveKit

**Date** : `2026-12-26`  
**Portée** : Parcours client Flutter LiveKit (`lib/` et `test/`)  
**Fichiers historiques conservés** : `serve-flutter.mjs`, `livekit_token_helper.mjs`, `Dockerfile.token-server`

---

## 1. Dépendances Node.js retirées du parcours client Flutter LiveKit

| Élément retiré du flux LiveKit Flutter | Avant | Après |
| --- | --- | --- |
| Source de jetons | `EndpointTokenSource(url: ...)` | `DevelopmentTokenSource(id: ...).cached()` |
| Endpoint HTTP personnalisé | `POST /api/livekit/token` | **Supprimé** du flux LiveKit (`_livekitServerTokenUri = null`) |
| Dépendance à une URL Cloud Run publique | Requise pour la prod | **Supprimée** du flux LiveKit |
| En-tête `Authorization` vers serveur Node.js | Prévu pour endpoint custom | **Non requis / absent** |
| Sonde Web `/api/live/status` pour LiveKit | Lisait `livekitConfigured` | Ignorée pour LiveKit (`_livekitServerEndpointConfigured = false`) |
| Panneau Paramètres LiveKit | Sélecteur Endpoint HTTPS / Dev Server | Champ unique **Token Server ID (LiveKit Cloud)** + **Nom de l’agent** |
| Signature de config `LiveSessionManager` | Dépendait de `effectiveLivekitTokenEndpointUrl` | Dépend uniquement de `effectiveLivekitDevTokenServerId` et `livekitAgentName` |

---

## 2. Preuve par analyse du code (`lib/`)

Recherche exhaustive dans `lib/` pour :
`EndpointTokenSource`, `/api/livekit/token`, `Authorization.*Bearer`, `LIVEKIT_API_SECRET`, `LIVEKIT_API_KEY`, `GOOGLE_API_KEY`.

- **Appels réseau ou code actif vers `/api/livekit/token`** : `0`
- **Instanciations de `EndpointTokenSource`** : `0`
- **En-têtes `Authorization: Bearer`** : `0`
- **Secrets privés intégrés dans Flutter** : `0`
- Seules occurrences textuelles restantes (commentaires / notice UI, aucun appel exécutable) :
  - `lib/services/user_settings.dart` (commentaires de documentation indiquant qu’aucun backend `/api/livekit/token` n’est requis)
  - `lib/screens/settings_screen.dart:621` (texte d’interface rappelant qu’aucun secret privé n’est stocké dans l’application)

---

## 3. Fichiers historiques conservés (non supprimés)

Les fichiers suivants sont volontairement conservés pour l’aperçu Web local, les tests historiques et les anciens transports WebSocket/WebRTC :
- `serve-flutter.mjs` (non requis par le parcours LiveKit Flutter)
- `livekit_token_helper.mjs` (non requis par le parcours LiveKit Flutter)
- `Dockerfile.token-server` (non requis par le parcours LiveKit Flutter)
- `test/livekit_token_helper.test.mjs` (`8/8 PASS`)

---

## 4. État des secrets et de l’agent Python existant

- **Secrets serveur (`serve-flutter.mjs`, PID actif après redémarrage conteneur)** : `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` toujours présents et non modifiés (valeurs jamais affichées).
- **Agent Python LiveKit Cloud** (`livekit_agent/src/agent.py`, `livekit_agent/src/model_config.py`) :
  - **Non modifié** et **non redéployé**.
  - **ID** : `CA_fvdMCSAAMbN9` (`live-assistant-gemini`, version `zCPCXD7WycVJ`, région `us-east`, déploiement `production`).
  - **Tests unitaires Python** : `14/14 OK`.
  - **Preuve en direct via `liveassistant-sll151`** : réveil propre (`Sleeping 0/1/1` → `Running 1/1/1`), dispatch et connexion Gemini Realtime API confirmés pour `gemini-4-live` (`context_update=True`, `~0,97–1,03 s`) et `gemini-3.8-live` (`context_update=False`, `~0,97–1,05 s`), arrêt propre (`CloseReason.JOB_SHUTDOWN error=None`).
  - **État des salles vérifié (`lk room list`)** : `0` salle résiduelle.
  - **Format des métadonnées préservé à 100 %** : `{"model": "...", "voice": "...", "language": "...", "instructions": "..."}`.

---

## 5. Préservation des transports et fonctionnalités audio

- `LiveTransportMode.livekit` est la valeur par défaut pour toute nouvelle installation.
- Les préférences explicitement enregistrées (`websocket`, `webrtc`) ne sont pas écrasées.
- Les composants suivants restent intacts :
  - `LiveSessionManager`
  - `LocalVadSilenceGate`
  - `AudioEchoGuard`
  - `SoLoud` / `record` (toujours isolés hors LiveKit)
  - Suppression des silences, echo cancellation, noise suppression, prébuffer audio, reconnexion automatique, `session_resumption`, `context_window_compression`.

---

## 6. Conclusion

La dépendance du client Flutter LiveKit envers le serveur Node.js (`/api/livekit/token` et `EndpointTokenSource`) est **retirée du chemin d’exécution** et **validée en direct** contre LiveKit Cloud avec le Token Server ID **`liveassistant-sll151`** pour les deux modèles (`gemini-4-live` et `gemini-3.8-live`). Aucune salle résiduelle ne subsiste. Seuls le média audio bidirectionnel client↔SFU (bloqué par le sandbox gVisor) et la compilation APK Android (JDK/Android SDK absents) restent à valider sur un environnement externe / téléphone Android réel.

> **Rappel sécurité** : le Development Token Server (`liveassistant-sll151`) émet des JWT sans authentification utilisateur avec `video.roomList: true` ; il convient au développement et aux tests personnels, mais pas à une distribution publique.
