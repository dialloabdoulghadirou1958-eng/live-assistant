# Tests réels des modèles Gemini Live (`gemini-4-live` et `gemini-3.8-live`)

**Date des tests** : 26 décembre 2026  
**Agent testé** : `CA_fvdMCSAAMbN9` (`live-assistant-gemini`, version `zCPCXD7WycVJ`, région `us-east`)  
**Plugin déployé** : `livekit-plugins-google==1.9.7` + `google-genai==3.12.0` (`vertexai=False`, `DEFAULT_GEMINI_API_VERSION = "v1beta"`)

---

## 1. Liste blanche stricte vérifiée

Les deux **seuls** identifiants autorisés dans :
- le catalogue Flutter (`lib/services/livekit/livekit_model_catalog.dart`),
- le serveur de jetons (`livekit_token_helper.mjs`),
- l'agent Python (`livekit_agent/src/model_config.py`),

sont :
1. `gemini-4-live`
2. `gemini-3.8-live`

Aucun fallback silencieux n'est autorisé. Tout identifiant tiers (ex. `gemini-live-1`, `google/gemini-4-live`) est rejeté en HTTP `400` par le serveur de jetons et en `ModelConfigError` par l'agent déployé.

---

## 2. Preuves réelles des logs LiveKit Cloud

### A. `gemini-4-live` (2 exécutions réelles)

**Exécution 1** — Room `audit-e2e-gemini-4-live-my4gevjn` (`RM_XupncfuVHg2L`, réveil depuis l'état `Sleeping`) :
- `13:27:42.668` : `Starting LiveKit session: room=audit-e2e-gemini-4-live-my4gevjn model=gemini-4-live voice=Puck lang=fr-FR developer_api=True context_update=True`
- `13:27:43.665` : `INFO livekit.plugins.google: connected to Gemini Realtime API` (**~997 ms** entre le démarrage de session et la connexion Gemini)
- `13:29:32.895` : `AgentSession closed: reason=CloseReason.JOB_SHUTDOWN error=None`

**Exécution 2** — Room `audit-relay-gemini-4-live-my4gj5fm` (agent déjà chaud) :
- `13:30:41.996` : démarrage session `gemini-4-live`
- `13:30:42.971` : `connected to Gemini Realtime API` (**~975 ms**)
- `13:32:05.532` : fermeture propre `CloseReason.JOB_SHUTDOWN`

### B. `gemini-3.8-live` (1 exécution réelle)

Room `audit-live-g38-1798291921` (dispatch direct `lk dispatch create`) :
- `13:32:01.770` : `Starting LiveKit session: room=audit-live-g38-1798291921 model=gemini-3.8-live voice=Kore lang=fr-FR developer_api=True context_update=False`
- `13:32:02.946` : `INFO livekit.plugins.google: connected to Gemini Realtime API` (**~1 176 ms**)

### C. Rejet d'un modèle interdit (`gemini-live-1`)

Room `audit-live-bad-1798291921` (dispatch direct `lk dispatch create`) :
- `13:32:02.450` : `ERROR live_assistant.agent: Session dispatch rejected: Modèle non autorisé 'gemini-live-1'. Modèles exclusivement autorisés : gemini-4-live, gemini-3.8-live.`
- `13:32:03.354` : `INFO livekit.agents: process exiting`

---

## 3. Capacités techniques vérifiées dans le wheel `livekit_plugins_google-1.9.7`

Source inspectée directement depuis PyPI (`livekit/plugins/google/realtime/realtime_api.py`) :

- Protocole vers Google Gemini : **WebSocket `wss://` (`BidiGenerateContent`)** via `self._client.aio.live.connect(...)` (`google-genai==3.12.0`).
- Version d'API par défaut : `v1beta`.
- Audio d'entrée attendu par Gemini : **PCM 16 kHz mono** (`INPUT_AUDIO_SAMPLE_RATE = 16000`, `INPUT_AUDIO_CHANNELS = 1`).
- Audio de sortie Gemini : **PCM 24 kHz mono** (`OUTPUT_AUDIO_SAMPLE_RATE = 24000`, `OUTPUT_AUDIO_CHANNELS = 1`).
- `MODELS_WITH_CONTEXT_UPDATE = ("gemini-4-live",)`
- `MODELS_WITH_BACKGROUND_REASONING = ("gemini-4-live",)`
- `MODELS_WITH_PARAMETERS_JSON_SCHEMA = ("3.1", "3.8")`
- `gemini-3.8-live` rejette `thinking_level` sur Developer API ; `model_config.py` n'injecte `thinking_config` sur aucun des deux modèles.
- Les deux modèles activent `session_resumption`, `context_window_compression` (sliding window), `input_audio_transcription` et `output_audio_transcription`.

---

## 4. Tableau comparatif mesuré / vérifié

| Critère | `gemini-4-live` | `gemini-3.8-live` |
|---|---|---|
| Sélectionnable dans l'app | Oui (`LiveKitModelCatalog`) | Oui (`LiveKitModelCatalog`) |
| Accepté par `/api/livekit/token` | Oui (HTTP `200`) | Oui (HTTP `200`) |
| Transmis dans `roomConfig.agents[0].metadata` | Oui | Oui |
| Accepté par l'agent déployé `CA_fvdMCSAAMbN9` | Oui | Oui |
| Connexion réelle Gemini Realtime API | **RÉUSSI** (`~975 ms` – `997 ms`) | **RÉUSSI** (`~1 176 ms`) |
| API cible (`vertexai=False`) | Gemini Developer API (`v1beta`) | Gemini Developer API (`v1beta`) |
| Mise à jour de contexte dynamique (`context_update`) | `True` | `False` |
| Raisonnement en arrière-plan | `True` | `False` |
| `parameters_json_schema` | `False` | `True` |
| `session_resumption` / `context_window_compression` | Activés | Activés |
| Échange vocal bidirectionnel complet depuis le client | **NON TESTABLE** (média WebRTC bloqué par gVisor) | **NON TESTABLE** (média WebRTC bloqué par gVisor) |
| Latence premier mot audio & barge-in réel | **NON TESTABLE** (pas d'audio client↔SFU dans le sandbox) | **NON TESTABLE** (pas d'audio client↔SFU dans le sandbox) |

---

## 5. Ce qui reste à valider sur appareil réel

1. Converser en français (voix masculine/féminine, tours courts et longs) sur les deux modèles depuis un téléphone Android connecté à un endpoint HTTPS public.
2. Mesurer le **temps jusqu'au premier audio (TTFA)**, la qualité de transcription (`lk.transcription`) et le **barge-in** (interruption pendant la parole de l'assistant).
3. Vérifier la consommation de jetons Gemini dans Google AI Studio / Cloud Console (non accessible depuis la CLI LiveKit).

---

## Mise à jour — Finalisation technique (26 décembre 2026)

- Revalidé côté serveur de jetons en mode `NODE_ENV=production` (port `3098` avec Bearer HMAC) : `gemini-4-live` → HTTP `200`, `gemini-3.8-live` → HTTP `200`, `gemini-live-1` → HTTP `400`.
- L'agent `CA_fvdMCSAAMbN9` (`zCPCXD7WycVJ`) n'a été ni redéployé ni modifié ; aucune room résiduelle (`lk room list` vide).
- Les mesures audio bidirectionnelles, TTFA, RTT, perte de paquets et `MB/min` restent `NON TESTABLE` dans gVisor et doivent être exécutées sur téléphone Android réel.
