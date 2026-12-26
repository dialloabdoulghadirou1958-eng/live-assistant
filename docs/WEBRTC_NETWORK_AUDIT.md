# Audit réseau WebRTC et architecture réelle — Live Assistant

**Date** : 26 décembre 2026  
**Constat clé** : L'intégration LiveKit **n'établit pas** un flux WebRTC direct entre le téléphone et Google Gemini. Elle repose sur une architecture en **3 sauts distincts** (deux sauts WebRTC/Opus et un saut WebSocket `wss://`).

---

## 1. Architecture réseau réelle (vérifiée dans le code, le wheel PyPI et les logs)

```text
+-----------------------+       WebRTC (SRTP / Opus)       +-------------------------+
|  Client Flutter       | <------------------------------> |  LiveKit Cloud SFU      |
|  (livekit_client      |   Signalisation: WSS /rtc/v1     |  live-assistant-        |
|   2.16.0)             |   ICE: UDP / TCP 7881 / TURN 443 |  lb3kx7yo (1.14.0)      |
+-----------------------+                                  +-------------------------+
                                                                        ^
                                                                        | WebRTC (Opus / RTP)
                                                                        | host udp:50010 / tcp:7881
                                                                        v
+-----------------------+     WebSocket wss:// (PCM)       +-------------------------+
|  Google Gemini API    | <------------------------------> |  Agent Python LiveKit   |
|  Developer v1beta     |   BidiGenerateContent            |  CA_fvdMCSAAMbN9        |
|  (in 16k / out 24k)   |   google-genai==3.12.0           |  (us-east, livekit 1.3) |
+-----------------------+                                  +-------------------------+
```

- **Saut 1 (Client ↔ LiveKit Cloud SFU)** : seul saut facturé sur le forfait mobile de l'utilisateur. Signalisation WSS (`/rtc/v1`), média WebRTC SRTP/Opus, contrôle ICE/STUN/TURN.
- **Saut 2 (LiveKit Cloud SFU ↔ Agent Python `us-east`)** : WebRTC Opus/RTP (candidats hôtes observés sur `161.115.179.x`, UDP `50010` / TCP `7881`).
- **Saut 3 (Agent Python ↔ Google Gemini Developer API `v1beta`)** : **WebSocket `wss://` (`BidiGenerateContent`)** via `self._client.aio.live.connect(...)`, PCM mono 16 kHz en entrée / 24 kHz en sortie. **Ce saut ne consomme pas le forfait mobile de l'utilisateur**, mais consomme les quotas Gemini API et la bande passante cloud de l'agent.

---

## 2. Sondes réseau réelles exécutées depuis le conteneur gVisor

| Cible | Protocole | Résultat réel | Interprétation |
|---|---|---|---|
| `live-assistant-lb3kx7yo.livekit.cloud:443` | TCP / TLS / WSS | **Ouvert (`19 ms`)** | Signalisation LiveKit Cloud opérationnelle |
| `live-assistant-lb3kx7yo.turn.livekit.cloud:443` | TCP | **Ouvert (`8 ms`)** | Port TURN/TLS accessible au niveau TCP |
| `stun.l.google.com:19302` | UDP STUN | **Timeout** | Trafic UDP sortant bloqué par le sandbox gVisor |
| `161.115.179.1:7881` | TCP média SFU | **Timeout** | Port média WebRTC bloqué par le sandbox gVisor |
| Chromium ↔ SFU (mode par défaut) | ICE / WebRTC | `could not establish pc connection` | Média impossible dans ce conteneur |
| Chromium ↔ SFU (`iceTransportPolicy: 'relay'`) | ICE TURN relay | `could not establish pc connection` | Échec d'établissement du relais depuis gVisor |

> **Important** : l'échec WebRTC ci-dessus provient de la sandbox réseau du conteneur de développement (gVisor) et non d'une panne de LiveKit Cloud — l'agent `CA_fvdMCSAAMbN9` rejoint la room et se connecte à Gemini en ~1 s. La connectivité client↔SFU doit toutefois être confirmée sur un réseau mobile 4G/5G réel (en vérifiant notamment le repli TURN/TLS `443` sur réseaux filtrés).

---

## 3. Anomalies WebRTC réelles détectées dans les logs de l'agent déployé

1. **Collision de codec Opus payload type `111` (BUNDLE)** :
   - Observed dans `sdp_offer_answer.cc:575` et `4170` : conflit entre `{usedtx: 1, useinbandfec: 1}` et `{useinbandfec: 1}` sur `audio/opus` `48000 Hz` 2 canaux (`INVALID_PARAMETER`).
   - Risque : selon les pairs, la négociation peut ignorer `usedtx=1` et augmenter fortement le débit montant pendant les silences.
   - Action recommandée : vérifier côté client et côté LiveKit Cloud/SDK si `SDP munging: Opus stereo enabled` et la collision DTX/FEC proviennent de `livekit==1.3.0` (agent) ou des options de publication client, puis valider sur une vraie capture `getStats()` / `chrome://webrtc-internals`.
2. **Avertissement de contrôle de congestion** :
   - `Inconsistent congestion control feedback types, ignoring all` observé dans les logs SDP de l'agent.
3. **Paramètres client incomplets dans `FlutterLiveKitRoomEngine`** (`lib/services/livekit/flutter_livekit_room_engine.dart:104-121`) :
   - Transmet `dtx: opus.useDtx` et `encoding: AudioEncoding(maxBitrate: opus.maxAverageBitrateBps)`.
   - Ne configure pas `ptime` / `maxptime` ni le forçage mono (`stereo=0`) par SDP côté LiveKit (contrairement au profil `OpusTuningConfig` qui documente `ptimeMs: 40` / `60`).
   - `collectRtpStats()` lit `AudioSenderStats` et `AudioReceiverStats`, mais **ne collecte pas** encore les statistiques ICE `candidate-pair` (`candidateType`, `protocol`, `currentRoundTripTime`).
4. **Erreur de fermeture bénigne** :
   - `RuntimeError: room session transport is closed` dans `remote_session.py:528` (`_write_loop`) immédiatement après `CloseReason.JOB_SHUTDOWN`.

---

## 4. Limite honnête sur les métriques WebRTC

Dans cet environnement, aucune session média client↔SFU n'ayant pu s'établir, les métriques suivantes sont **NON TESTABLES** et ne doivent **pas** être estimées comme des mesures :
- Paire de candidats ICE sélectionnée (`host` / `srflx` / `relay` / `udp` / `tcp`)
- Codec effectif négocié (`audio/opus`, `stereo`, `usedtx`, `ptime`)
- RTT média bout-en-bout, gigue (`jitter`), perte de paquets (`packetsLost`)
- Débit SRTP réel montant/descendant (`bytesSent` / `bytesReceived`)

---

## Mise à jour — Finalisation technique (26 décembre 2026)

- **Investigation complète SDP Opus PT `111`** : voir `docs/OPUS_SDP_INVESTIGATION.md`. L'avertissement `sdp_offer_answer.cc:575` / `4170` provient du saut **SFU ↔ Agent Python (`livekit==1.3.0`)** et non du client Flutter ; il ne bloque pas la connexion Gemini Realtime API. DTX (`usedtx: 1`) est conservé et aucun patch SDP risqué n'a été appliqué.
- **Transport par défaut** : `LiveTransportMode.livekit` est désormais le défaut pour les nouvelles installations (`docs/WEBRTC_DEFAULT_TRANSPORT_VALIDATION.md`).
