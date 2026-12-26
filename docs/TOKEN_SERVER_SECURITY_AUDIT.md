# Audit de sécurité du serveur de jetons (`serve-flutter.mjs` & `livekit_token_helper.mjs`)

**Date** : 26 décembre 2026

---

## 1. Garde-fous implémentés et vérifiés

| Domaine | Protection réelle | Preuve |
|---|---|---|
| **Fail-closed en production** | Si `NODE_ENV=production` et ni `LIVEKIT_TOKEN_AUTH_SECRET` ni `LIVEKIT_CLIENT_TOKENS` ne sont définis (sauf opt-in explicite `LIVEKIT_ALLOW_ANONYMOUS_TOKENS=1`), `POST /api/livekit/token` retourne **HTTP `503`**. | Testé réellement sur port `3098` (`503`) + test unitaire Node `8/8`. |
| **Authentification `Bearer`** | Vérification `Authorization: Bearer <token>` via HMAC-SHA256 (`issueSignedClientToken` / `verifyBearerAuth`) avec expiration (`exp`), portée (`scope: livekit:token`) et comparaison temps constant (`crypto.timingSafeEqual`). Support optionnel de jetons statiques `LIVEKIT_CLIENT_TOKENS` (≥ 16 car.). | `401` sans jeton / jeton invalide / expiré ; `200` avec jeton HMAC valide. |
| **Identité non falsifiable** | Lorsqu'un utilisateur est authentifié, `sub` du JWT LiveKit provient du jeton vérifié côté serveur (`authenticatedSubject`), jamais de `participant_identity` fourni dans le JSON. | Testé dans `test/livekit_token_helper.test.mjs` (`spoofed-id` ignoré → `verified-user-42`). |
| **Limitation de débit (`TokenRateLimiter`)** | Fenêtre glissante (`LIVEKIT_RATE_LIMIT_WINDOW_MS`, défaut `10 min`) avec 3 plafonds : par utilisateur (`12`), par IP (`20`), et par nombre de salles distinctes créées (`6`). Retourne **HTTP `429`** + en-tête `Retry-After`. | Test unitaire + test HTTP réel (`3rd req -> 429, Retry-After: 600`). |
| **Durée de vie bornée des JWT** | Durée par défaut abaissée de `3600 s` à **`900 s` (15 min)**, plafond strict à **`1800 s` (30 min)**, plancher `60 s`. | `expires_in: 900`, test de dépassement `99999` → plafonné à `1800`. |
| **Liste blanche stricte des modèles** | Seuls `gemini-4-live` et `gemini-3.8-live` sont acceptés. Aucun fallback silencieux. | `gemini-live-1` rejeté en HTTP `400`. |
| **Validation stricte des entrées** | Regex `^[A-Za-z0-9._\-:]{1,128}$` sur `room_name`, `participant_identity`, `agent_name`. Corps JSON plafonné à `64 KiB` (`413`). `instructions` tronquées à `16 000` caractères. | Testé en unitaire et HTTP. |
| **CORS sans wildcard `*`** | Liste explicite `LIVEKIT_ALLOWED_ORIGINS` en production ; sinon correspondance stricte `Origin` vs `X-Forwarded-Host` / `Host`. Origine non autorisée → **HTTP `403`**. Absence d'`Origin` autorisée uniquement pour clients natifs Android/curl (protégés par `Bearer`). | Testé (`evil.example` → `403`, `app.example.com` → `ACAO` exact). |
| **Hygiène des secrets et journaux** | Aucun JWT, aucun en-tête `Authorization`, aucune clé API écrit dans les logs. `sanitizeLogText()` masque `AIza...`, JWT `eyJ...`, `Bearer ...` et query params sensibles. | Scan statique : `0` secret littéral. |

---

## 2. Limites connues avant ouverture publique massive

1. **Aucun fournisseur d'identité utilisateur (Firebase Auth / Supabase) n'est actuellement intégré au projet.** `verifyBearerAuth` fournit la vérification cryptographique côté serveur, mais la délivrance des jetons de session utilisateur (écran de connexion mobile/web) devra être raccordée à un fournisseur d'identité réel (recommandé : Firebase Auth ID Token ou Supabase Auth JWT) avant distribution grand public.
2. **Stockage du rate limiter** : `TokenRateLimiter` utilise actuellement la mémoire de l'instance (`in-memory-single-instance`). En environnement serverless multi-instances (Cloud Run autoscaling), brancher un store partagé atomique (Redis / Memorystore / Upstash) est indispensable pour garantir une limite globale exacte.
3. **Configuration proxy** : derrière Cloud Run / load balancer, `resolveClientIp` lit le premier élément de `X-Forwarded-For` ; vérifier que le proxy en amont réécrit ou normalise cet en-tête afin d'éviter toute usurpation d'IP.
4. **Ne jamais inclure `LIVEKIT_TOKEN_AUTH_SECRET`, `LIVEKIT_API_SECRET` ou `GOOGLE_API_KEY` dans Flutter.**
