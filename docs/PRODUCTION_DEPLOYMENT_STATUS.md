# État du déploiement public — Serveur de jetons LiveKit

**Date** : 26 décembre 2026  
**Statut global** : **PARTIEL** — Serveur de jetons durci, testé localement en mode `production` et prêt en conteneur (`Dockerfile.token-server`), **non déployé sur une URL HTTPS publique** faute d'outil/autorisation `gcloud` et `docker` dans ce conteneur.

---

## 1. Environnement de déploiement vérifié

- `K_SERVICE` est présent (conteneur d'aperçu AI Studio Cloud Run), mais **`gcloud`**, **`docker`**, **`sudo`** et les identifiants GCP de déploiement sont **absents**.
- Les URLs externes testées réellement depuis ce conteneur :
  - `https://ais-pre-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app/api/live/status` → **HTTP `404`**
  - `https://ais-dev-uk5mx6eldwytk2tt55rgxd-405902477635.europe-west2.run.app/api/live/status` → **HTTP `302`** (redirection d'authentification nginx AI Studio, inutilisable depuis Android)
- Aucun déploiement factice n'a été créé.

---

## 2. Préparation reproductible (`Dockerfile.token-server`)

Un fichier `Dockerfile.token-server` (image `node:22-alpine`, utilisateur non-root `appuser`, port `PORT=8080`, `HOST=0.0.0.0`, `NODE_ENV=production`) a été ajouté à la racine du projet. Il embarque uniquement :
- `package.json` (`ws`)
- `serve-flutter.mjs`
- `livekit_token_helper.mjs`
- `build/web/` (optionnel si l'app Web est servie conjointement)

Commande de déploiement Cloud Run à exécuter depuis un poste disposant de `gcloud` et du projet GCP cible :

```bash
gcloud run deploy live-assistant-token-server \
  --source . \
  --dockerfile Dockerfile.token-server \
  --region europe-west2 \
  --allow-unauthenticated \
  --set-env-vars="NODE_ENV=production,LIVEKIT_URL=wss://live-assistant-lb3kx7yo.livekit.cloud,LIVEKIT_TOKEN_TTL_SECONDS=900,LIVEKIT_ALLOWED_ORIGINS=https://VOTRE_DOMAINE" \
  --set-secrets="LIVEKIT_API_KEY=LIVEKIT_API_KEY:latest,LIVEKIT_API_SECRET=LIVEKIT_API_SECRET:latest,LIVEKIT_TOKEN_AUTH_SECRET=LIVEKIT_TOKEN_AUTH_SECRET:latest"
```

*(Option `--allow-unauthenticated` au niveau Cloud Run car `serve-flutter.mjs` applique sa propre authentification `Authorization: Bearer` avec rejet `401` / fail-closed `503`.)*

---

## 3. Routes exposées et tests réels exécutés

| Route | Méthode | Résultat réel local (`NODE_ENV=production`, port `3098`) | Résultat aperçu AI Studio (`localhost:3000`, `NODE_ENV=development`) |
|---|---|---|---|
| `/healthz` | `GET` / `HEAD` | **HTTP `200`** `{"ok":true}` | **HTTP `200`** `{"ok":true}` |
| `/api/live/status` | `GET` / `HEAD` | **HTTP `200`** (`authRequired: true`, `tokenTtlSeconds: 900`, `rateLimitMode: "in-memory-single-instance"`) | **HTTP `200`** (`livekitConfigured: true`, `authRequired: false`, `tokenTtlSeconds: 900`) |
| `/api/livekit/token` sans secret auth en prod | `POST` | **HTTP `503`** (fail-closed) | N/A (mode dev) |
| `/api/livekit/token` `Origin` non autorisée | `POST` | **HTTP `403`** | **HTTP `403`** |
| `/api/livekit/token` sans `Bearer` (prod) | `POST` | **HTTP `401`** (`WWW-Authenticate: Bearer realm="live-assistant"`) | N/A (mode dev) |
| `/api/livekit/token` modèle `gemini-live-1` | `POST` | **HTTP `400`** | **HTTP `400`** |
| `/api/livekit/token` `gemini-4-live` valide | `POST` | **HTTP `200`** (`expires_in: 900`, CORS strict) | **HTTP `200`** (`expires_in: 900`) |
| `/api/livekit/token` `gemini-3.8-live` valide | `POST` | **HTTP `200`** | **HTTP `200`** |
| `/api/livekit/token` au-delà du quota | `POST` | **HTTP `429`** (`Retry-After: 600`) | Actif (limite IP / salles) |

---

## 4. Blocage exact pour la mise en ligne publique

1. Absence de `gcloud`, `docker` et d'autorisation de déploiement Cloud Run dans le conteneur AI Studio.
2. Nécessité de définir `LIVEKIT_TOKEN_AUTH_SECRET` (≥ 16 car.) ou `LIVEKIT_CLIENT_TOKENS` dans Secret Manager avant démarrage en `NODE_ENV=production`.
3. Pour un déploiement multi-instances Cloud Run, remplacer le compteur en mémoire (`in-memory-single-instance`) par un store atomique partagé (ex. Redis/Memorystore ou Upstash).
