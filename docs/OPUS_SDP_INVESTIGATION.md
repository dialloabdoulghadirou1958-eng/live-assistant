# Investigation technique — Collision SDP Opus PT 111 (`usedtx: 1`)

**Date** : 26 décembre 2026  
**Décision** : **Aucune modification SDP risquée appliquée.** DTX (`usedtx: 1`) conservé. Aucun redéploiement de l'agent `CA_fvdMCSAAMbN9`.

---

## 1. Preuves verbatim capturées dans les logs LiveKit Cloud

Logs réels extraits de l'agent déployé `CA_fvdMCSAAMbN9` (`livekit==1.3.0`, `livekit-agents==1.9.7`, région `us-east`) sur **deux sessions distinctes** (`audit-e2e-gemini-4-live-my4gevjn` et `audit-relay-gemini-4-live-my4gj5fm`) :

1. `(sdp_munging_detector.cc:141): SDP munging: Opus stereo enabled.` (`WARNING`, logger `livekit`)
2. `(sdp_offer_answer.cc:575): A BUNDLE group contains a codec collision between {payload_type: 111, codec: {mime_type: audio/opus, clock_rate: 48000, num_channels: 2, parameters: {minptime: 10, usedtx: 1, useinbandfec: 1}}} and {payload_type: 111, codec: {mime_type: audio/opus, clock_rate: 48000, num_channels: 2, parameters: {minptime: 10, useinbandfec: 1}}}` (`ERROR`, logger `livekit`)
3. `(sdp_offer_answer.cc:4170): Bundled payload type collision: ...` (`ERROR`, logger `livekit`)
4. `(sdp_offer_answer.cc:5511): Warning: Inconsistent congestion control feedback types, ignoring all.` (`ERROR`, logger `livekit`)

---

## 2. Origine technique identifiée

- **Côté concerné** : **saut 2 (LiveKit Cloud SFU `1.14.0` ↔ agent Python `livekit==1.3.0`)**.
- **Ce n'est PAS provoqué par le client Flutter** : `lib/services/webrtc/sdp_opus_optimizer.dart` n'est utilisé que par le transport direct Gemini (`gemini_webrtc_transport.dart`) et **jamais** par `FlutterLiveKitRoomEngine`. Les logs ci-dessus se sont produits avant même qu'un flux média client↔SFU ne s'établisse.
- **Cause** : dans une même négociation BUNDLE côté `libwebrtc`, une section média décrit `payload_type: 111` (`audio/opus/48000/2`) avec `minptime=10;usedtx=1;useinbandfec=1`, tandis qu'une autre section décrit le même payload type `111` avec `minptime=10;useinbandfec=1` (sans `usedtx=1`). Parallèlement, le SDK LiveKit applique un SDP munging interne pour activer `stereo=1` côté décodeur (RFC 7587 §7.1).

---

## 3. Effet fonctionnel réellement observé

- **Connexion agent ↔ Gemini** : **non bloquée** — les deux sessions ont atteint `connected to Gemini Realtime API` en **~975 ms** et **~997 ms** et se sont terminées proprement (`CloseReason.JOB_SHUTDOWN`, `error=None`).
- **Effet sur le débit mobile (`Client ↔ SFU`) et sur l'audio réel** : **NON TESTABLE** dans ce conteneur (média WebRTC bloqué par gVisor). Il n'est pas prouvé à ce stade que cette alerte côté agent dégrade la qualité audio ou désactive `usedtx=1` sur la liaison client↔SFU.

---

## 4. Pourquoi aucun correctif agressif n'a été appliqué

- Désactiver `usedtx=1` dégraderait inutilement la consommation mobile pendant les silences.
- Imposer un payload type différent ou réécrire le SDP de l'agent risquerait de casser la compatibilité avec LiveKit Cloud SFU `1.14.0`.
- Redéployer `CA_fvdMCSAAMbN9` n'est pas justifié tant qu'aucune anomalie audio ou surconsommation réelle n'a été constatée sur un vrai client.

## 5. Protocole de vérification sur appareil réel / Chromium externe

1. Établir une session LiveKit depuis un navigateur desktop (hors sandbox gVisor) ou un téléphone Android.
2. Ouvrir `chrome://webrtc-internals` et inspecter les lignes `m=audio`, `a=rtpmap:111 opus/48000/2` et `a=fmtp:111` de l'offre et de la réponse **Client ↔ SFU**.
3. Comparer le débit montant `bytesSent` en **3 min de silence** vs **3 min de parole** : si `bytesSent` chute fortement pendant le silence, DTX fonctionne effectivement sur la liaison facturée au forfait mobile.
4. Si la collision PT `111` côté agent s'avère affecter une mise à jour future de `livekit` (`> 1.3.0`), tester d'abord la montée de version SDK dans un environnement de préproduction avant tout changement en production.
