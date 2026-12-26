# Validation du transport par défaut — LiveKit WebRTC

**Date** : 26 décembre 2026

---

## 1. Ancien comportement vs nouveau comportement

| Élément | Avant | Après |
|---|---|---|
| Valeur initiale `UserSettings._transportMode` | `LiveTransportMode.websocket` | **`LiveTransportMode.livekit`** |
| Valeur initiale `GeminiDiagnostics._transportMode` | `LiveTransportMode.websocket` | **`LiveTransportMode.livekit`** |
| `GeminiDiagnosticsSnapshot.empty.transportMode` | `LiveTransportMode.websocket` | **`LiveTransportMode.livekit`** |
| Nouvelle installation (`gemini_transport_mode` absent) | Démarrait en WebSocket | **Démarre en LiveKit WebRTC** |
| Préférence existante enregistrée (`websocket` ou `webrtc`) | Conservée | **Strictement conservée** (marqueur `gemini_transport_mode_explicit = 'true'`) |
| Valeur persistée corrompue / inconnue | Repli vers WebSocket | Repli propre vers **`LiveTransportMode.livekit`** |
| Fallback silencieux vers WebSocket en cas d'échec LiveKit | Interdit | **Toujours interdit** (`LiveSessionManager` affiche une erreur explicite) |
| WebSocket historique | Présent | **Intégralement conservé** (sélectionnable dans Paramètres) |

---

## 2. Logique de migration implémentée (`lib/services/user_settings.dart`)

- Clés de stockage sécurisé :
  - `gemini_transport_mode` : transport choisi (`livekit`, `webrtc` ou `websocket`).
  - `gemini_transport_mode_explicit` : drapeau posé à `'true'` dès qu'un choix utilisateur est détecté ou modifié via `setTransportMode()`.
- Dans `load()` :
  1. Si `gemini_transport_mode` contient une valeur valide (`livekit`, `webrtc` ou `websocket`), elle est **préservée telle quelle** (aucun écrasement arbitraire d'un choix manuel). Si le drapeau explicite manquait (préférence héritée d'une version antérieure), il est posé à `'true'`.
  2. Si `gemini_transport_mode` est absent (`null`) ou inconnu/corrompu, le transport actif passe à `LiveTransportMode.livekit`.

---

## 3. Tests et preuves disponibles

- **Tests unitaires ajoutés dans `test/user_settings_test.dart`** :
  - `defaults to LiveKit WebRTC on fresh installs`
  - `preserves explicitly saved transport preference across reload` (`websocket` puis `webrtc`)
  - `falls back to LiveKit WebRTC when saved transport is unknown`
- **Vérification statique** : `flutter analyze --no-pub` → `No issues found! (ran in 16.7s)`.
- **Build Web release** : `flutter build web --release --no-pub --no-wasm-dry-run` → `✓ Built build/web` (`47.7s`).
- **Exécution de `flutter test`** : **NON TESTABLE** dans ce conteneur (`clang` absent, requis par le hook natif Linux `flutter_soloud-5.6.1/hook/build.dart:412:5`). À exécuter sur un poste doté de `clang` ou macOS/Windows.

---

## 4. Isolation confirmée du chemin LiveKit

Quand `transportMode == LiveTransportMode.livekit` :
- `LiveSessionManager` délègue exclusivement à `LiveKitTransport` / `FlutterLiveKitRoomEngine` (`livekit_client 2.16.0`).
- Un jeton est demandé à `POST /api/livekit/token` (ou `DevelopmentTokenSource` en mode test explicite).
- Seuls `gemini-4-live` et `gemini-3.8-live` sont transmis dans `roomConfig.agents[0].metadata`.
- Ni `AudioRecorder` (`record`) ni `SoLoud` ne sont ouverts.
