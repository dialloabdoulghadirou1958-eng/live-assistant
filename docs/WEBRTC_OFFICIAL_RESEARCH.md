# Recherche technique officielle — Gemini Live Interactions API & WebRTC

**Date de vérification** : 22 décembre 2026  
**Sources officielles consultées** :
- Google Gemini Live API : <https://ai.google.dev/gemini-api/docs/live>
- Google Gen AI JS SDK (`googleapis/js-genai`) : <https://github.com/googleapis/js-genai>
- Google Gen AI Python SDK (`googleapis/python-genai`) : <https://github.com/googleapis/python-genai>
- Exemples officiels Gemini Live : <https://github.com/google-gemini/gemini-live-api-examples>
- Package `flutter_webrtc` sur pub.dev : <https://pub.dev/packages/flutter_webrtc>
- Documentation Flutter : <https://docs.flutter.dev/>
- Documentation Android : <https://developer.android.com/>
- Spécification WebRTC : <https://webrtc.org/>

---

## 1. Endpoints officiels Live Interactions API (`v1beta`)

Base URL : `https://generativelanguage.googleapis.com`

| Étape | Méthode & endpoint | Authentification | Corps / Réponse |
|---|---|---|---|
| Créer une interaction | `POST /v1beta/interactions` | `x-goog-api-key: <clé>` | JSON `{ "model", "store": false, "system_instruction", ... }` → `{ "id", ... }` |
| Émettre un jeton temporaire | `POST /v1beta/interactions/{id}/auth_tokens` | `x-goog-api-key: <clé>` | JSON optionnel `{ "expire_time": "<ISO-8601>" }` → `{ "name", "auth_token": "auth_tokens/<64-hex>", "expire_time" }` |
| Révoquer un jeton | `DELETE /v1beta/interactions/{id}/auth_tokens/{token}` | `x-goog-api-key: <clé>` | HTTP `200`/`204` |
| Échange SDP WebRTC | `POST /v1beta/interactions/{id}:webrtc?auth_token=<token>` | Jeton scopé `auth_token` | Requête `Content-Type: application/sdp` (offre SDP brute) → Réponse `application/sdp` (réponse SDP brute) |

---

## 2. Comportement de `"store": false`
- Obligatoire pour les sessions **Live Interactions API**.
- Désactive la rétention serveur inter-sessions (confidentialité et conformité).
- **Conséquence directe** : pas de reprise à long terme via `previous_interaction_id` après fermeture complète de l'interaction. En cas de perte définitive nécessitant une nouvelle session, le client crée une **nouvelle** interaction et un **nouveau** jeton temporaire.

---

## 3. Jetons temporaires (`auth_tokens`)
- **Portée** : strictement limitée à une seule interaction (`interaction.id`).
- **Format** : `auth_tokens/<64 caractères hexadécimaux>`.
- **Durée de vie (`expire_time`)** :
  - Défaut serveur : **30 minutes**.
  - Plafond serveur : **20 heures**.
  - Bonne pratique appliquée dans `LocalGeminiBackend` : demander un TTL court (ex. **15 minutes**) couvrant la session.
- **Réutilisation** : valide pour la connexion initiale **et** les reconnexions sur le même `interaction.id` jusqu'à expiration ou révocation.
- **Expiration en cours d'appel** : le jeton contrôle uniquement le handshake (connexion/reconnexion). Une session déjà active continue tant qu'elle n'est pas fermée ou coupée.
- **Restrictions** : `interaction.update` est refusé (`PERMISSION_DENIED`) avec un jeton `auth_tokens/...` (les modifications de configuration doivent passer par une session backend ou une nouvelle interaction).
- **Révocation** : appel `DELETE /v1beta/interactions/{id}/auth_tokens/{token}` effectué lors de l'arrêt propre de la session.

---

## 4. Transport WebRTC & DataChannel `"events"`
- **Média audio** : pistes RTP natives (Opus adaptatif, FEC/PLC, NetEQ, annulation d'écho, suppression de bruit et AGC natifs WebRTC).
- **DataChannel** : canal nommé **`"events"`** (`RTCDataChannel`, ordonné) transportant les événements JSON bidirectionnels :
  - Transcriptions temps réel : `output.transcript` / `output.transcript.delta`, `input.transcript` / `input.transcript.delta` (parsing tolérant aux variantes de champs `delta` / `text`).
  - Cycle de vie : `interaction.completed`, `interaction.requires_reconnection`.
  - Erreurs : `error` (objet `error.message` / `error.code`).
  - Appels d'outils / métadonnées (extensible).
- **Serveurs ICE** : STUN public Google (`stun:stun.l.google.com:19302`) par défaut ; TURN injectable optionnellement pour les réseaux mobiles NAT stricts.
- **Modèles SDK officiels JS** : `@google/genai >= 3.11.0` expose `InteractionWebRTCTransport` et `interactions.authTokens.create`. Le package Dart `gemini_live 2026.12.20` n'expose **pas** encore ce transport ; d'où l'implémentation directe avec `flutter_webrtc`.

---

## 5. Modèles examinés

| Identifiant | Transport supporté | État vérifié (2026-12-22) | Usage |
|---|---|---|---|
| `gemini-live-1` | Live Interactions WebRTC & WS | **GA** | Dialogue vocal tour-par-tour avec barge-in, 70+ langues |
| `gemini-live-duplex-1` | Live Interactions WebRTC (`v1beta`) | **Disponible (`v1beta`)** | Audio/vidéo full-duplex continu sur timeline partagée (ne supporte pas les tours texte discrets en cours de session) |
| `gemini-4-live` | `BidiGenerateContent` WebSocket | **Disponible (`v1beta`)** | Modèle par défaut existant de Live Assistant (WebSocket). Compatibilité directe WebRTC **non confirmée** |
| `gemini-3.8-live-extended-thinking` | `BidiGenerateContent` WebSocket | **Disponible (`v1beta`)** | Raisonnement approfondi (conservé en mode WebSocket) |

> **Point de vigilance `gemini-live-duplex-1`** : les tours texte discrets mid-session ne sont pas pris en charge sur `gemini-live-duplex-1`. L'UI et `GeminiWebRTCTransport` reflètent explicitement cette contrainte plutôt que de simuler un envoi.

---

## 6. Compatibilité `flutter_webrtc`
- Dernière version vérifiée sur pub.dev : **`1.8.0`** (publiée le 14 décembre 2026).
- SDK Dart requis : `>=3.3.0 <4.0.0` (compatible Dart `3.14.4`).
- Dépendances principales : `dart_webrtc ^1.9.0`, `webrtc_interface ^1.6.0`, `web ^1.0.0`, `path_provider ^2.0.2`, `collection ^1.17.0`, `logger ^2.0.2+1`.
- Android : `minSdk >= 21` (Flutter 3.50 cible `minSdk 24`), Java 8+ (projet configuré Java 17). Compatible avec AGP `9.3.1` / Gradle `9.5.0` (des avertissements KGP hérités peuvent apparaître selon la configuration du plugin).
- Licence : MIT (dépôt officiel `github.com/cloudwebrtc/flutter-webrtc`).
