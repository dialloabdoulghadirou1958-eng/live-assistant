# Configuration Automatique des Secrets & Sécurisation du Serveur LiveKit

**Date de vérification** : `2026-12-26`  
**Projet LiveKit Cloud** : `Live Assistant` (`wss://live-assistant-lb3kx7yo.livekit.cloud`)  
**Agent déployé (non modifié)** : `CA_fvdMCSAAMbN9` (`live-assistant-gemini`, version `zCPCXD7WycVJ`, région `us-east`)  
**Statuts autorisés** : `RÉUSSI`, `PARTIEL`, `ÉCHEC`, `ACTION UTILISATEUR REQUISE`

> **Transparence sécurité** : Aucune valeur de secret (existante ou générée en mémoire pour les tests) n’a été affichée, journalisée, enregistrée dans un fichier `.env` ou écrite dans le dépôt.  
> **Transparence outil** : Aucun outil ni API officielle n’existe dans ce conteneur pour créer ou modifier les entrées du gestionnaire de secrets de Google AI Studio. Tout secret généré pendant les tests a existé **exclusivement en mémoire vive (RAM)** le temps des tests isolés.

---

## 1. Synthèse exécutive

| Domaine | Statut | Détail vérifié |
| --- | --- | --- |
| Analyse exacte des 5 variables dans le code | `RÉUSSI` | Vérification directe dans `livekit_token_helper.mjs` et `serve-flutter.mjs` (anomalie de nom détectée : `LIVEKIT_RATE_LIMIT_USER_MAX`). |
| Préservation des secrets existants (`LIVEKIT_*`, `GOOGLE_API_KEY`) | `RÉUSSI` | `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` présents dans le serveur ; `GOOGLE_API_KEY` intact sur l’agent LiveKit Cloud. |
| Santé de l’agent LiveKit Cloud `CA_fvdMCSAAMbN9` | `RÉUSSI` | `Running`, `1/1/1`, `us-east`, `zCPCXD7WycVJ`, `0` salle résiduelle (`lk room list`). |
| Enregistrement des 5 variables dans le gestionnaire de secrets AI Studio | `ACTION UTILISATEUR REQUISE` | Aucun accès API/outil depuis le conteneur pour écrire dans l’interface *Secrets* de Google AI Studio. |
| Tests automatisés de sécurité HTTP/JWT/CORS/Rate Limit/Concurrence | `RÉUSSI` | `15/15` contrôles HTTP isolés en `NODE_ENV=production` + re-test HTTP `413` + `8/8` tests Node + `14/14` tests Python. |
| Correction du rejet HTTP `413` sur corps JSON > 64 KiB | `RÉUSSI` | `readJsonBody` modifié dans `serve-flutter.mjs` pour répondre proprement `HTTP 413` avec `Connection: close`. |
| Compatibilité immédiate du client Flutter Web si auth activée | `PARTIEL` | `EndpointTokenSource` n’envoie pas encore d’en-tête `Authorization: Bearer` ; activer `LIVEKIT_TOKEN_AUTH_SECRET` maintenant bloquera la preview Web en `HTTP 401`. |
| Déploiement public externe (`ais-pre-...`) | `ACTION UTILISATEUR REQUISE` | `ais-pre-...` répond `HTTP 404`, `ais-dev-...` répond `HTTP 302` ; `gcloud` et `docker` sont absents du conteneur. |

---

## 2. Vérification des noms exacts, formats et valeurs recommandées

L’inspection de `livekit_token_helper.mjs`, `serve-flutter.mjs` et `.env.example` confirme les points suivants :

| Nom affiché / demandé | Nom exact lu dans le code | Obligatoire ? | Format exact | État actuel (serveur local) | Valeur recommandée | Type |
| --- | --- | --- | --- | --- | --- | --- |
| `LIVEKIT_TOKEN_AUTH_SECRET` | `LIVEKIT_TOKEN_AUTH_SECRET` | Oui en production (`fail-closed 503`) | Chaîne ≥ 16 car. (recommandé : 32 octets CSPRNG en base64url = 43 car.) | `UNSET` | Générer via `openssl rand -base64 32` ou `crypto.randomBytes(32).toString('base64url')` directement dans le gestionnaire de secrets | Secret |
| `LIVEKIT_CLIENT_TOKENS` | `LIVEKIT_CLIENT_TOKENS` | Non (facultative) | Liste CSV de jetons statiques ≥ 16 car. chacun (ce n’est **pas** du JSON) | `UNSET` | **Laisser vide** pour une app Android/Web publique (ne jamais embarquer un jeton statique dans l’APK) | Secret (si utilisé en serveur-à-serveur) |
| `LIVEKIT_ALLOWED_ORIGINS` | `LIVEKIT_ALLOWED_ORIGINS` | Non (défaut : `Host`/`X-Forwarded-Host`) | Liste CSV d’origines `http(s)://...` exactes (jamais `*`) | `UNSET` | `https://ais-dev-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app,https://ais-pre-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app` | Variable ordinaire |
| `LIVEKIT_TOKEN_TTL_SECONDS` | `LIVEKIT_TOKEN_TTL_SECONDS` | Non | Entier borné entre `60` et `1800` secondes | `UNSET` | `900` (15 minutes ; défaut du code) | Variable ordinaire |
| `LIVEKIT_RATE_LIMIT_USER` | **`LIVEKIT_RATE_LIMIT_USER_MAX`** *(corrigé)* | Non | Entier ≥ 1 (requêtes par utilisateur et par fenêtre) | `UNSET` | `12` (défaut du code) | Variable ordinaire |

### Précisions critiques

1. **Nom exact de la 5ᵉ variable** : `LIVEKIT_RATE_LIMIT_USER` n’est **lu nulle part** dans le code. La variable réellement lue à `livekit_token_helper.mjs:68` est **`LIVEKIT_RATE_LIMIT_USER_MAX`**. Les variables compagnes optionnelles sont :
   - `LIVEKIT_RATE_LIMIT_IP_MAX` (défaut : `20`)
   - `LIVEKIT_RATE_LIMIT_ROOMS_MAX` (défaut : `6`)
   - `LIVEKIT_RATE_LIMIT_WINDOW_MS` (défaut : `600000`, soit 10 minutes)
2. **Justification du TTL `900 s` vs `3600 s`** : `livekit_token_helper.mjs` borne volontairement la durée de vie des JWT LiveKit à `[60, 1800]` secondes (`DEFAULT_TOKEN_TTL_SECONDS = 900`, `MAX_TOKEN_TTL_SECONDS = 1800`). Un TTL de `15 minutes` (`900 s`) réduit la fenêtre d’exposition en cas de fuite d’un jeton participant, tout en laissant largement le temps de rejoindre la session WebRTC.
3. **Origine absente (Android natif)** : `isCorsOriginAllowed` autorise l’absence d’en-tête `Origin` afin que l’application Flutter Android native puisse appeler `/api/livekit/token`, tout en restant protégée par l’authentification `Authorization: Bearer`.
4. **Limitation de débit en mémoire** : `TokenRateLimiter` fonctionne en mode **`in-memory-single-instance`**. Il est exact sur une instance unique (y compris sous concurrence), mais **non partagé** entre plusieurs instances Cloud Run. Un déploiement multi-instances nécessitera Redis/Memorystore ou Firestore.

---

## 3. Vérification des secrets existants & de l’environnement

Présence relevée dans le processus actif `node serve-flutter.mjs` (valeurs jamais lues ni affichées) et sur LiveKit Cloud :

| Variable | Emplacement | État | Détail |
| --- | --- | --- | --- |
| `NODE_ENV` | Processus `serve-flutter.mjs` | `RÉUSSI` | `SET` (`development`) |
| `LIVEKIT_URL` | Processus `serve-flutter.mjs` | `RÉUSSI` | `SET` (`len=43`) |
| `LIVEKIT_API_KEY` | Processus `serve-flutter.mjs` | `RÉUSSI` | `SET` (`len=15`) |
| `LIVEKIT_API_SECRET` | Processus `serve-flutter.mjs` | `RÉUSSI` | `SET` (`len=43`) |
| `GOOGLE_API_KEY` | Agent LiveKit Cloud `CA_fvdMCSAAMbN9` | `RÉUSSI` | Présent (`Created/Updated: 2026-12-25T19:59:50Z`, non modifié) |
| `GEMINI_API_KEY` | Processus `serve-flutter.mjs` | `PARTIEL` | `UNSET` (utilisé uniquement pour l’ancien chemin proxy WebSocket/WebRTC direct, non requis par `/api/livekit/token`) |
| `LIVEKIT_TOKEN_AUTH_SECRET` | Processus `serve-flutter.mjs` | `ACTION UTILISATEUR REQUISE` | `UNSET` |
| `LIVEKIT_CLIENT_TOKENS` | Processus `serve-flutter.mjs` | `RÉUSSI` | `UNSET` (recommandé vide pour client public) |
| `LIVEKIT_ALLOWED_ORIGINS` | Processus `serve-flutter.mjs` | `ACTION UTILISATEUR REQUISE` | `UNSET` |
| `LIVEKIT_TOKEN_TTL_SECONDS` | Processus `serve-flutter.mjs` | `PARTIEL` | `UNSET` (utilise défaut `900`) |
| `LIVEKIT_RATE_LIMIT_USER_MAX` | Processus `serve-flutter.mjs` | `PARTIEL` | `UNSET` (utilise défaut `12`) |

### État de l’agent LiveKit Cloud (inchangé)
- **ID** : `CA_fvdMCSAAMbN9`
- **Nom** : `live-assistant-gemini`
- **Version** : `zCPCXD7WycVJ`
- **Région / Environnement** : `us-east` / `production`
- **Statut** : `Running` (`1/1/1`, CPU `92m / 2`, RAM `1.2 / 4GB`, dernière observation `2026-12-26T13:58:23Z`)
- **Salles actives (`lk room list`)** : `0`

### Absence d’outil d’écriture vers le gestionnaire de secrets AI Studio
L’inspection des variables d’environnement et des outils déclarés confirme qu’**aucune API, CLI ou outil** ne permet depuis ce conteneur d’enregistrer une valeur dans le panneau *Secrets* de Google AI Studio. Écrire un fichier `.env` local ne configure pas le gestionnaire de secrets AI Studio ; aucun `.env` contenant des secrets n’a donc été créé.

---

## 4. Génération sécurisée du secret & correction appliquée

### Secret éphémère de test (RAM uniquement)
- Généré via `crypto.randomBytes(32).toString('base64url')` (`32` octets d’entropie, `43` caractères encodés).
- Jamais affiché, jamais écrit sur disque, détruit à la fin du processus de test.
- **Non enregistré dans Google AI Studio** (`ACTION UTILISATEUR REQUISE`).

### Amélioration technique appliquée dans `serve-flutter.mjs`
Lors du test de charge volumineuse (> `64 KiB`), `readJsonBody` appelait immédiatement `req.destroy()`, provoquant une réinitialisation TCP avant l’envoi de la réponse HTTP `413`.
- **Correction chirurgicale** : `readJsonBody` met désormais le flux en pause (`req.pause()`), vide le tampon et rejette une seule fois avec `PAYLOAD_TOO_LARGE` ; la route `POST /api/livekit/token` renvoie proprement **`HTTP 413`** avec `Connection: close` puis ferme le socket sur l’événement `finish`.
- **Preuve après correction** : re-test `node:http` → `{"status":413,"connection":"close"}` et serveur immédiatement sain sur la requête suivante (`HTTP 400` sur JSON malformé).

---

## 5. Résultats complets des tests automatisés

Tous les tests HTTP ont été exécutés sur des instances isolées de `serve-flutter.mjs` en mode **`NODE_ENV=production`** (ports `3094` à `3098`) avec des identifiants éphémères en mémoire :

| Test | Statut | Résultat observé |
| --- | --- | --- |
| Génération CSPRNG 32 octets | `RÉUSSI` | `entropy_bytes=32`, `encoded_len=43`, `value_logged=false` |
| Mode production sans secret (`fail-closed`) | `RÉUSSI` | `HTTP 503` (`AUTH_NOT_CONFIGURED`) |
| `GET /api/live/status` en production | `RÉUSSI` | `HTTP 200`, `mode=production`, `authRequired=true`, `authConfigured=true`, `tokenTtlSeconds=900`, `rateLimitMode=in-memory-single-instance`, aucune fuite de clé |
| CORS allowlist (dev, pre, evil, sans `*`) | `RÉUSSI` | `dev=204`, `pre=204`, `evil=403`, aucun `Access-Control-Allow-Origin: *` |
| Auth manquante / invalide / expirée / altérée / mauvais scope | `RÉUSSI` | `missing=401` (`WWW-Authenticate: Bearer`), `invalid=401`, `expired=401` (`AUTH_EXPIRED`), `tampered=401`, `wrong_scope=403` (`AUTH_SCOPE_INVALID`) |
| `gemini-4-live` (auth valide, sans `Origin` = Android) | `RÉUSSI` | `HTTP 200`, signature HS256 valide, `sub=user-alice` forcé (usurpation ignorée), `exp-iat=900s` |
| `gemini-3.8-live` (auth valide, `Origin` autorisée) | `RÉUSSI` | `HTTP 200`, signature HS256 valide, `exp-iat=900s`, en-tête CORS exact |
| Bornage TTL (`99999` → `1800`, `10` → `60`) | `RÉUSSI` | `99999->1800s`, `10->60s` |
| Modèles interdits (`gemini-live-1`, `gemini-2.5-flash`) | `RÉUSSI` | `HTTP 400` (`MODEL_DISALLOWED`) pour les deux |
| JSON malformé / métadonnées manquantes / room invalide | `RÉUSSI` | `bad_json=400`, `missing_meta=400` (`METADATA_MISSING`), `bad_room=400` (`ROOM_INVALID`) |
| Corps JSON > `64 KiB` (après correctif) | `RÉUSSI` | `HTTP 413`, `Connection: close`, serveur reste sain |
| Rate limiting séquentiel (`USER_MAX=4`) | `RÉUSSI` | `200,200,200,200,429` (`RATE_LIMIT_USER`, `Retry-After > 0`) |
| Rate limiting sous concurrence (`Promise.all`, 12 reqs, `USER_MAX=4`) | `RÉUSSI` | Exactement `4 × 200`, `8 × 429`, `0 × 5xx`, `/healthz` = `200` |
| Quota de création de salles distinctes (`ROOMS_MAX=2`) | `RÉUSSI` | `room-A=200`, `room-B=200`, `room-A=200`, `room-C=429` (`RATE_LIMIT_ROOMS`) |
| Audit des logs stdout/stderr des serveurs de test | `RÉUSSI` | `0` secret, `0` JWT (`eyJ...`), `0` jeton Bearer dans les logs |
| Tests unitaires Node (`test/livekit_token_helper.test.mjs`) | `RÉUSSI` | `8/8 PASS` (`130.7 ms`) |
| Tests unitaires Python (`livekit_agent/tests`) | `RÉUSSI` | `14/14 OK` (`0.007 s`) |
| Analyse statique Flutter (`flutter analyze --no-pub`) | `RÉUSSI` | `No issues found! (11.5 s)` |
| Enregistrement effectif dans AI Studio Secrets Manager | `ACTION UTILISATEUR REQUISE` | Impossible par outil/API depuis le conteneur |
| Test E2E authentifié contre l’URL publique `ais-pre-...` | `ÉCHEC` | URL publique retourne `HTTP 404` (non déployée publiquement) |

---

## 6. Scan de sécurité final (code client & serveur)

- **Périmètre** : `78` fichiers scannés (`lib/`, `android/`, `web/`, `serve-flutter.mjs`, `livekit_token_helper.mjs`).
- **Résultat** : **`RÉUSSI`** — `0` clé API codée en dur, `0` JWT littéral, `0` jeton Bearer statique dans Flutter/Android/Web.
- **3 occurrences informatives vérifiées (aucun secret)** :
  - `lib/screens/settings_screen.dart:630` : texte d’interface expliquant qu’*« Aucun secret (GOOGLE_API_KEY, LIVEKIT_API_SECRET) n’est stocké dans l’app »*.
  - `livekit_token_helper.mjs:168` & `188` : commentaire JSDoc et message d’erreur HTTP `401` mentionnant `Authorization: Bearer`.

---

## 7. Compatibilité client Flutter & avertissement critique avant activation

- Dans `lib/services/livekit/flutter_livekit_room_engine.dart:83`, la connexion utilise actuellement :
  ```dart
  source = lk.EndpointTokenSource(url: uri);
  ```
  **Sans en-tête `Authorization: Bearer`.**
- **Conséquence directe** : si vous renseignez `LIVEKIT_TOKEN_AUTH_SECRET` ou `LIVEKIT_CLIENT_TOKENS` dans Google AI Studio **avant** d’implémenter une authentification utilisateur réelle côté Flutter (ex. Firebase Auth + jeton de session envoyé en `Authorization: Bearer`), le serveur passera immédiatement à `authRequired: true` (y compris en `NODE_ENV=development`) et **l’aperçu Web recevra `HTTP 401`** sur `POST /api/livekit/token`.

---

## 8. État du déploiement & vérifications réseau

| Point de contrôle | Résultat | Statut |
| --- | --- | --- |
| `http://localhost:3000/healthz` | `HTTP 200` (`{"ok":true}`) | `RÉUSSI` |
| `http://localhost:3000/api/live/status` | `HTTP 200` (`livekitConfigured: true`, `authRequired: false`, `authConfigured: false`, `tokenTtlSeconds: 900`, `rateLimitMode: in-memory-single-instance`) | `RÉUSSI` |
| `https://ais-dev-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app/api/live/status` | `HTTP 302` (protégé par authentification plateforme) | `PARTIEL` |
| `https://ais-pre-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app/api/live/status` | `HTTP 404` (non publié / non accessible) | `ACTION UTILISATEUR REQUISE` |

---

## 9. Ce qui n’a pas pu être automatisé (actions utilisateur requises)

1. **Saisir les variables dans Google AI Studio → Secrets** (aucun outil/API d’écriture disponible) :
   - `LIVEKIT_TOKEN_AUTH_SECRET` : générer localement avec `openssl rand -base64 32` (≥ 32 octets) — *à activer uniquement en même temps que l’authentification côté client Flutter*.
   - `LIVEKIT_CLIENT_TOKENS` : laisser **vide**.
   - `LIVEKIT_ALLOWED_ORIGINS` : `https://ais-dev-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app,https://ais-pre-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app`
   - `LIVEKIT_TOKEN_TTL_SECONDS` : `900`
   - `LIVEKIT_RATE_LIMIT_USER_MAX` : `12` *(corrigé depuis `LIVEKIT_RATE_LIMIT_USER`)*
2. **Ajouter une authentification utilisateur réelle côté Flutter** avant d’exiger `LIVEKIT_TOKEN_AUTH_SECRET` sur l’environnement de production/preview afin que `EndpointTokenSource` transmette un jeton `Authorization: Bearer` court et individuel.
3. **Déployer publiquement le serveur de jetons** (`Dockerfile.token-server`) sur Cloud Run ou un hébergeur HTTPS externe (`gcloud` et `docker` sont absents de ce conteneur), avec un store de rate limiting distribué (Redis/Memorystore/Firestore) en cas de mise à l’échelle multi-instances.
