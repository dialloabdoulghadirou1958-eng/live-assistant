# Sécurité — Backend local embarqué & Gemini Live WebRTC

Date : 2026-12-22  
Portée : `LocalGeminiBackend`, `RemoteGeminiBackend`, `GeminiInteractionService`, `GeminiTokenService`, `GeminiWebRTCTransport`, `GeminiDiagnostics`, `UserSettings`.

---

## 1. Avertissement fondamental : le backend embarqué n'est PAS une frontière de sécurité

Un backend embarqué dans l'application Android (y compris en code Dart `in-process` ou sur un serveur HTTP `127.0.0.1` local) **s'exécute sur l'appareil contrôlé par l'utilisateur**. Il ne protège **pas** une clé API Gemini longue durée contre :

- la rétro-ingénierie de l'APK/AAB (chaînes, `--dart-define`, ressources) ;
- l'inspection dynamique en mémoire (Frida, débogueur, dump heap) ;
- la lecture d'un stockage chiffré sur appareil rooté ou compromis ;
- l'interception TLS via certificat utilisateur ajouté sur un émulateur/appareil de test.

**Conséquence :**
- **`LocalGeminiBackend`** est acceptable uniquement pour un **usage personnel** (clé saisie par l'utilisateur et stockée dans `flutter_secure_storage`) ou pour le **développement local explicite** (`--dart-define=GEMINI_DEV_API_KEY=...`).
- **Pour toute distribution publique, store ou multi-utilisateurs**, il est obligatoire de basculer vers **`RemoteGeminiBackend`** derrière un serveur de confiance (Cloud Run, Cloud Functions, Edge Function, backend maison) qui conserve `GEMINI_API_KEY` côté serveur, authentifie les utilisateurs, applique des quotas/rate-limits et ne renvoie que des jetons éphémères `auth_tokens/...`.

---

## 2. Modèle de menaces et mesures appliquées

| Menace | Niveau | Mesure implémentée | Limite résiduelle |
|---|---|---|---|
| Clé API en dur dans le dépôt | Critique | Aucune clé API dans le code source, `pubspec.yaml`, les tests ou la doc. `GEMINI_DEV_API_KEY` est lu uniquement via `String.fromEnvironment`. | Ne jamais inclure `--dart-define=GEMINI_DEV_API_KEY` dans une build publique. |
| Exposition de socket local à d'autres apps Android | Élevé | `LocalGeminiBackend` fonctionne **en mémoire dans le processus Dart** : **aucun port TCP n'est ouvert** sur l'appareil. | — |
| Fuite de clé/jeton dans les logs ou l'UI de diagnostic | Élevé | `sanitizeSensitiveMessage()` masque les clés (`AIza...`), jetons (`auth_tokens/...`), paramètres `?key=` / `?auth_token=` et valeurs `Bearer`/`x-goog-api-key`. `GeminiEphemeralToken.toString()` est systématiquement rédigé (`[REDACTED]`). L'écran « Diagnostic de session » n'affiche que le statut et l'expiration du jeton, jamais sa valeur ni le SDP. | La valeur en mémoire reste nécessaire le temps de la requête HTTPS. |
| Réutilisation ou vol d'un jeton WebRTC | Moyen | Jetons **éphémères** et **scopés à une seule interaction** (`POST /v1beta/interactions/{id}/auth_tokens`, expiration bornée entre `1 min` et `20 h`). Révocation `DELETE` en best-effort à la fermeture de session. | Un appel déjà établi reste actif si le jeton expire en cours d'appel (comportement officiel API). |
| Persistance involontaire de l'audio/contexte côté serveur | Moyen | Création d'interaction avec `"store": false` explicite. | La reconnexion doit recréer une interaction (pas de reprise transparente côté serveur). |
| Usurpation d'endpoint distant ou downgrade HTTP | Élevé | `RemoteGeminiBackend` refuse les URL non-HTTPS (sauf `127.0.0.1` / `localhost` / `::1` pour les tests locaux). | Le pinning de certificat TLS n'est pas configuré par défaut. |
| Injection de modèle ou paramètres invalides | Faible | Liste blanche / validation de format des identifiants de modèle et normalisation du TTL avant tout appel réseau. | — |
| Bascule silencieuse WebRTC → WebSocket | Moyen | Aucun fallback silencieux : toute erreur WebRTC est exposée clairement à l'utilisateur ; le choix de transport reste explicite dans les Paramètres. | — |
| Exposition de la clé en paramètre d'URL WebSocket Web | Moyen (existant) | Sur WebRTC, l'échange SDP utilise un **jeton éphémère** `?auth_token=...`, et la création d'interaction/jeton utilise l'en-tête HTTP `x-goog-api-key` (sur IO). | En mode WebSocket navigateur, l'API standard `WebSocket` interdit les en-têtes personnalisés (`?key=...`). |

---

## 3. Flux de secrets dans `LocalGeminiBackend`

```text
Clé utilisateur (flutter_secure_storage)
  ou dev (--dart-define=GEMINI_DEV_API_KEY)
        │
        ▼ (en-tête HTTPS x-goog-api-key uniquement)
POST /v1beta/interactions          (store: false)
POST /v1beta/interactions/{id}/auth_tokens
        │
        ▼ (jeton éphémère auth_tokens/... uniquement)
POST /v1beta/interactions/{id}:webrtc?auth_token=...
        │  Content-Type: application/sdp
        ▼
RTCDataChannel "events" + RTP Opus chiffré (DTLS-SRTP)
        │
        ▼ (fermeture)
DELETE /v1beta/interactions/{id}/auth_tokens/{token}  (best-effort)
```

---

## 4. Liste de vérification avant publication publique

1. Déployer un service backend HTTPS (ex. Cloud Run) implémentant :
   - `POST /session` → crée l'interaction (`store: false`) et émet un `auth_token` de courte durée (ex. 5–15 min).
   - `POST /token` → renouvelle un `auth_token` pour une interaction active appartenant à l'utilisateur authentifié.
   - `DELETE /token` → révoque un jeton éphémère à la fermeture.
2. Configurer l'application avec `--dart-define=GEMINI_BACKEND_URL=https://votre-backend.example.com` (sans `GEMINI_DEV_API_KEY`).
3. Protéger les endpoints backend par authentification utilisateur, CORS strict, quotas par compte et journalisation sans secret.
4. Remplacer la signature debug de `android/app/build.gradle.kts` et le `applicationId` hérité (`com.jumia.jumia`).
5. Auditer les logs crash/analytics (si ajoutés plus tard) pour vérifier qu'aucune valeur sensible (`auth_token`, `sdp`, `x-goog-api-key`) ne sort de l'appareil.
