# Migration de l’authentification Flutter vers LiveKit Development Token Server

**Date** : `2026-12-26`  
**Projet LiveKit Cloud** : `Live Assistant` (`wss://live-assistant-lb3kx7yo.livekit.cloud`)  
**Agent existant (non modifié, non redéployé)** : `CA_fvdMCSAAMbN9` (`live-assistant-gemini`, version `zCPCXD7WycVJ`, région `us-east`, déploiement `production`)  
**SDK Flutter vérifié (`pubspec.lock`)** : `livekit_client 2.16.0`

---

## 1. Ancienne architecture vs nouvelle architecture

### Ancienne architecture
`Flutter -> EndpointTokenSource (HTTP POST /api/livekit/token) -> serve-flutter.mjs / Node.js -> JWT signé -> LiveKit Cloud -> live-assistant-gemini -> Gemini Live`

### Nouvelle architecture
`Flutter -> DevelopmentTokenSource(id: tokenServerId).cached() -> https://cloud-api.livekit.io/api/v2/sandbox/connection-details (en-tête X-Sandbox-ID) -> JWT LiveKit Cloud -> live-assistant-gemini (production) -> Gemini Live`

- Aucun serveur backend Node.js n’est plus requis pour le parcours LiveKit Flutter.
- Aucun secret privé (`LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `GOOGLE_API_KEY`) n’est embarqué dans l’application Flutter.

---

## 2. Token Server ID

- **Statut** : `CONFIGURÉ ET VÉRIFIÉ`
- **Token Server ID (identifiant client non secret)** : `liveassistant-sll151`
- **Endpoint officiel appelé** : `https://cloud-api.livekit.io/api/v2/sandbox/connection-details` (en-tête `X-Sandbox-ID: liveassistant-sll151`)
- **Résolution côté Flutter (`lib/services/user_settings.dart`)** :
  1. Valeur enregistrée dans les préférences utilisateur (écran Paramètres)
  2. `--dart-define=LIVEKIT_DEV_TOKEN_SERVER_ID=<id>` à la compilation
  3. Valeur par défaut intégrée : `UserSettings.defaultDevTokenServerId = 'liveassistant-sll151'`
- **Contrôle négatif** : un identifiant inexistant (`invalid-nonexistent-sandbox-999999`) retourne `HTTP 404` (`record not found`) en `242 ms`.

---

## 3. Implémentation Flutter (`livekit_client 2.16.0`)

1. **`lib/services/livekit/flutter_livekit_room_engine.dart`** :
   - Remplacement complet de `lk.EndpointTokenSource` par `lk.DevelopmentTokenSource(id: devServerId).cached()`.
   - Vérification de l’API réelle installée (`DevelopmentTokenSource`, `TokenRequestOptions`, `CachingTokenSource`, `TokenSourceHttpException`, `response.hasValidToken()`).
   - Passage des options officielles :
     - `roomName` (unique par session)
     - `participantIdentity` (unique par session, préfixe `android-user` / `web-user`)
     - `participantName` (`Utilisateur`)
     - `agentName` (`live-assistant-gemini`)
     - `agentMetadata` (objet JSON sérialisé inchangé : `model`, `voice`, `language`, `instructions`)
     - `agentDeployment` (`null` / vide pour cibler explicitement le déploiement **`production`** existant)
   - Validation locale de l’expiration JWT (`response.hasValidToken()`), invalidation du cache en cas d’erreur HTTP ou de jeton invalide, et messages d’erreur en français sans journaliser aucun JWT ni corps brut.
   - Import inutilisé `../user_settings.dart` supprimé.

2. **`lib/services/livekit/livekit_room_engine.dart`** :
   - Ajout du champ optionnel `agentDeployment` sur `LiveKitSessionConnectRequest` (défaut `null` → déploiement `production`).
   - Conservation intégrale de `toAgentMetadataJson()`.

3. **`lib/services/livekit/livekit_transport.dart`** :
   - Génération résistante aux collisions (`timestamp` base36 + `4` octets `Random.secure()`) pour `roomName` et `participantIdentity`.
   - Validation directe de `devTokenServerId` (plus aucune dépendance à `tokenEndpointUrl` ni à HTTPS custom backend).
   - Libellé diagnostic mis à jour : `LiveKit Cloud · Development Token Server`.
   - Validation stricte conservée sur les deux seuls modèles autorisés : `gemini-4-live` et `gemini-3.8-live`.

4. **`lib/services/user_settings.dart`** :
   - Valeur par défaut du mode LiveKit : `LiveKitTokenSourceMode.developmentServer`.
   - `defaultDevTokenServerId = 'liveassistant-sll151'`.
   - `hasLiveKitTokenConfiguration` dépend exclusivement de `effectiveLivekitDevTokenServerId.isNotEmpty`.
   - `LiveTransportMode.livekit` reste la valeur par défaut pour toute nouvelle installation, sans écraser les préférences explicitement sauvegardées (`websocket`, `webrtc`).
   - Les fonctionnalités audio (`LocalVadSilenceGate`, `AudioEchoGuard`, `SoLoud`, prébuffer, reconnexion, `session_resumption`, `context_window_compression`) sont intégralement préservées.

5. **`lib/screens/settings_screen.dart`** :
   - Panneau LiveKit simplifié autour du champ **Token Server ID (LiveKit Cloud)** (placeholder et libellé actif liés à `defaultDevTokenServerId` / `effectiveLivekitDevTokenServerId`) et du **Nom de l’agent LiveKit (dispatch)** (`live-assistant-gemini`).
   - Suppression du sélecteur `_TokenModeSelector` et du contrôleur `_livekitEndpointController`.
   - Avertissement de sécurité explicite : le Development Token Server est destiné au développement / tests personnels et ne doit pas être utilisé tel quel pour une distribution publique.

6. **Tests mis à jour** :
   - `test/livekit_transport_test.dart` (rejet ID vide, unicité `roomName`/`participantIdentity`, `agentDeployment == null`, métadonnées JSON `gemini-4-live` & `gemini-3.8-live`, timeouts et erreurs agent).
   - `test/user_settings_test.dart` (défaut `liveassistant-sll151` sur installation fraîche, surcharge personnalisée indépendante de `/api/livekit/token`, conservation des transports sauvegardés).

---

## 4. Vérification du renouvellement / cache (`CachingTokenSource`)

L’inspection du code source `livekit_client-2.16.0/lib/src/token_source/caching.dart` confirme :
- `DevelopmentTokenSource(id).cached()` utilise `InMemoryTokenStore` et `isResponseExpired(response)` (tolérance par défaut de `60 s`).
- Les jetons valides sont réutilisés automatiquement pour des `TokenRequestOptions` identiques.
- Chaque nouvelle session génère un `roomName` et une `participantIdentity` uniques, déclenchant donc la récupération d’un nouveau JWT.
- En cas d’erreur HTTP (`400`, `401/403`, `404`, `429`, `5xx`) ou de jeton invalide, le cache est invalidé immédiatement et une erreur lisible est remontée à l’utilisateur.

---

## 5. Preuves réelles contre LiveKit Cloud (`liveassistant-sll151`)

### 5.1 Vérification des revendications JWT (aucun JWT journalisé)

| Test | Statut | Résultat mesuré |
| --- | --- | --- |
| `gemini-4-live` | `HTTP 200` (`1096 ms`) | `server_url: wss://live-assistant-lb3kx7yo.livekit.cloud`, `ttl_seconds: 900`, `video: {roomList: true, roomJoin: true, room: "live-assistant-verify-...", canUpdateOwnMetadata: true}`, `roomConfig.agents[0]: {agentName: "live-assistant-gemini", deployment: null, metadata: {model: "gemini-4-live", voice: "Puck", language: "fr-FR", instructions: "..."}}` |
| `gemini-3.8-live` | `HTTP 200` (`483 ms`) | Structure identique valide, `metadata.model: "gemini-3.8-live"` |
| ID invalide (`invalid-nonexistent-sandbox-999999`) | `HTTP 404` (`242 ms`) | Rejet propre (`record not found`) |

### 5.2 Tests réels de dispatch end-to-end (signalisation `/rtc` + agent `CA_fvdMCSAAMbN9` + Gemini Realtime API)

Réveil propre de l’agent existant (`Sleeping 0/1/1` → `Running 1/1/1`, `us-east`, version `zCPCXD7WycVJ`) à l’aide **exclusivement** du JWT émis par `liveassistant-sll151` :

| Modèle | Room | Job ID | Jeton HTTP | Ouverture WS `/rtc` | Connexion Gemini Realtime API (logs `lk agent logs`) | Arrêt |
| --- | --- | --- | --- | --- | --- | --- |
| `gemini-4-live` (run 1) | `live-assistant-e2e-6b2fd0ed-066ba1` | `AJ_ujkd6fFXpRG6` | `200` (`420 ms`) | `61 ms` (`14` frames, close `1000`) | Agent `ACTIVE` (`tracks: 1`, `~5,3 s`), `connected to Gemini Realtime API` (`14:36:33.542Z`) | `CloseReason.JOB_SHUTDOWN error=None` |
| `gemini-3.8-live` (run 1) | `live-assistant-e2e-6b2fd110-91ab17` | `AJ_pbiTinwrcHZX` | `200` (`204 ms`) | `47 ms` (`14` frames, close `1000`) | `model=gemini-3.8-live voice=Puck lang=fr-FR developer_api=True context_update=False` (`14:37:05.512Z`), `RoomIO linked` (`14:37:06.330Z`), `connected to Gemini Realtime API` (`14:37:06.558Z`, `~1,05 s`) | `CloseReason.JOB_SHUTDOWN error=None` |
| `gemini-4-live` (run 2) | `live-assistant-log-6b2fd154-376806` | `AJ_2w8UaLKS24vU` | `200` | OK | `model=gemini-4-live ... context_update=True` (`14:38:13.755Z`), `RoomIO linked` (`14:38:14.529Z`), `connected to Gemini Realtime API` (`14:38:14.787Z`, `~1,03 s`) | `CloseReason.JOB_SHUTDOWN error=None` |
| `gemini-3.8-live` (run 2) | `live-assistant-log-6b2fd161-ba7b80` | `AJ_kryZjTMQPEMt` | `200` | OK | `model=gemini-3.8-live ... context_update=False` (`14:38:26.290Z`), `connected to Gemini Realtime API` (`14:38:27.256Z`, `~0,97 s`) | `CloseReason.JOB_SHUTDOWN error=None` |
| `gemini-4-live` (run 3) | `live-assistant-proof-6b2fd17e-bf8fc5` | `AJ_Yi4MiJJREZ4S` | `200` | OK | `model=gemini-4-live ... context_update=True` (`14:38:55.436Z`), `connected to Gemini Realtime API` (`14:38:56.409Z`, `~0,97 s`) | `CloseReason.JOB_SHUTDOWN error=None` |
| `gemini-3.8-live` (run 3) | `live-assistant-proof-6b2fd189-700719` | `AJ_jZdZCUtTAd9w` | `200` | OK | `model=gemini-3.8-live ... context_update=False` (`14:39:06.042Z`), `connected to Gemini Realtime API` (`14:39:07.080Z`, `~1,04 s`) | `CloseReason.JOB_SHUTDOWN error=None` |

- **Nettoyage vérifié** : `lk room list` est **vide** (`0` salle résiduelle ; `live-assistant-proof-6b2fd189-700719` déjà expirée/supprimée).
- **Avertissements SDP non bloquants connus** (identiques aux audits précédents) : `Bundled payload type collision ... payload_type: 111` et `Inconsistent congestion control feedback types` côté SFU↔Agent, sans impact sur la connexion Gemini ni la publication de la piste audio (`tracks: 1`).

---

## 6. Résultats synthétiques des vérifications

| Vérification | Statut | Détail |
| --- | --- | --- |
| API `livekit_client 2.16.0` inspectée | `RÉUSSI` | `DevelopmentTokenSource`, `TokenRequestOptions.agentDeployment`, `CachingTokenSource` vérifiés |
| Token Server ID `liveassistant-sll151` & récupération JWT | `RÉUSSI` | `HTTP 200` (`204–1096 ms`), `ttl_seconds: 900`, rejet `HTTP 404` sur ID invalide |
| Signalisation LiveKit Cloud + dispatch `CA_fvdMCSAAMbN9` | `RÉUSSI` | WS `/rtc` ouvert (`47–61 ms`), agent `ACTIVE` (`tracks: 1`), `zCPCXD7WycVJ` non redéployé |
| Métadonnées & connexion Gemini (`gemini-4-live` & `gemini-3.8-live`) | `RÉUSSI` | `context_update=True` (`4-live`) / `False` (`3.8-live`), connexion Gemini en `~0,97–1,05 s` |
| Audio bidirectionnel WebRTC client↔SFU | `PARTIEL` | Piste audio agent publiée et Gemini connecté ; flux média UDP/TCP `7881` bloqué par sandbox gVisor (à valider sur téléphone Android réel / navigateur hors gVisor) |
| Tests Python (`livekit_agent/tests`) | `RÉUSSI` | `14/14 OK` |
| Tests Node (`test/livekit_token_helper.test.mjs`) | `RÉUSSI` | `8/8 PASS` |
| Lint serveur (`node --check serve-flutter.mjs`) | `RÉUSSI` | Aucune erreur syntaxique |
| Hygiène `lib/` (zéro backend Node / zéro secret) | `RÉUSSI` | `0` appel exécutable vers `EndpointTokenSource`, `/api/livekit/token`, `Authorization: Bearer` ou clés API privées |
| `flutter test` dans ce conteneur | `NON TESTABLE` | `clang` absent (`flutter_soloud-5.6.1/hook/build.dart` échoue sur Linux) |
| `flutter analyze` & `flutter build web --release` finaux | `PARTIEL` | Avant le redémarrage conteneur (`14:17`), `flutter pub get` + `flutter analyze` n’avaient signalé qu’un import inutilisé (corrigé depuis) ; `/home/appuser/flutter` et `build/web` ont été réinitialisés par le redémarrage |
| Build APK Android (`flutter build apk --release`) | `NON TESTABLE` | `java`, `javac`, `gradle`, `adb` et Android SDK absents |

---

## 7. Limites de sécurité et points restants

- **Sécurité du Development Token Server (`liveassistant-sll151`)** : les JWT émis accordent notamment `video.roomList: true`, `roomJoin: true` et `canUpdateOwnMetadata: true` (`ttl_seconds: 900`), sans authentification utilisateur devant `X-Sandbox-ID`. Cette configuration est **destinée exclusivement au développement / tests personnels** et ne doit **pas** être distribuée publiquement sans authentification serveur dédiée.
- Aucun secret privé (`LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `GOOGLE_API_KEY`) n’est présent dans le code Flutter ni dans les métadonnées.
- Aucun JWT complet n’est journalisé ou stocké dans ce rapport.
- **Validation restante hors conteneur** : compiler l’APK Android (`flutter build apk --release`) sur un poste disposant du SDK Android et valider l’audio bidirectionnel réel (micro ↔ haut-parleur) sur un véritable téléphone Android hors sandbox gVisor.
