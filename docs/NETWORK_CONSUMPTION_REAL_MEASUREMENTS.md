# Mesures réelles de consommation réseau — Live Assistant

**Date** : 26 décembre 2026  
**Principe méthodologique** : aucune donnée de consommation (octets, Ko, Mo, Mo/min) n'est inventée ni extrapolée comme « mesurée ». Seuls les faits directement observables sont reportés.

---

## 1. Résumé de mesurabilité

| Grandeur | Statut dans ce conteneur | Raison |
|---|---|---|
| Trafic WebRTC RTP client↔SFU (`bytesSent`, `bytesReceived`) | **NON TESTABLE** | Le sandbox gVisor bloque UDP STUN et TCP `7881` (`could not establish pc connection`) |
| Trafic OS Android par UID (`TrafficStats.getUidRxBytes` / `TxBytes`) | **NON TESTABLE** | Aucun téléphone Android, émulateur, `adb`, Java/Gradle ni Android SDK disponible |
| Trafic cellulaire facturé opérateur (IP/UDP/TCP/TLS/ICE/retransmissions) | **NON TESTABLE** | Nécessite un appareil physique sur réseau 4G/5G |
| Trafic HTTP de signalisation locale (`POST /api/livekit/token`) | **Vérifié fonctionnel** | Requête JSON unique avant session (~quelques centaines d'octets hors en-têtes TLS) |
| Configuration des profils Opus / WebSocket dans le code | **Vérifiée** | Voir tableau section 3 |

---

## 2. Diagnostic Android natif ajouté (`TrafficStats`)

Pour permettre de vraies mesures OS par UID sur téléphone Android sans confondre compteurs applicatifs (RTP/estimations) et volume réseau total du processus :

- **`android/app/src/main/kotlin/com/jumia/jumia/MainActivity.kt`** : ajout du `MethodChannel("live_assistant/network_stats")` exposant `getUidByteCounters` (`TrafficStats.getUidRxBytes(Process.myUid())` et `TrafficStats.getUidTxBytes(Process.myUid())`, gestion explicite de `TrafficStats.UNSUPPORTED` / `-1L`).
- **`lib/services/platform_network_stats.dart`** : wrapper Dart `PlatformNetworkStats.readUidCounters()` + `UidTrafficCounters` + `UidTrafficDelta` qui retourne proprement `unsupported` sur Web, desktop, iOS et tests unitaires, et sépare explicitement :
  - `totalMoDecimal` (**`Mo`**, base décimale `10^6` octets utilisée par les opérateurs mobiles),
  - `totalMioBinary` (**`Mio`**, base binaire `2^20` octets).

> **Note de vérification** : `flutter analyze` vérifie le code Dart, mais la compilation Kotlin/Android n'a **pas** pu être exécutée ici (`java`, `gradle`, Android SDK absents). Elle doit être validée lors du premier `flutter build apk` sur poste de développement.

---

## 3. Anomalie d'unité détectée dans `BandwidthMeter`

Dans `lib/services/bandwidth_meter.dart` (lignes 310-339) :
- `formatTotal()` et `formatPerMinute()` **divisent par `1024`** (base binaire KiB/MiB = **`Kio` / `Mio`**),
- mais affichent les libellés décimaux **`Ko` / `Mo`**.

Ce comportement n'a **pas** été modifié afin de ne pas casser `test/bandwidth_meter_test.dart` (qui vérifie explicitement `'2.0 Ko'` pour `2048` et `'2.00 Mo'` pour `2 * 1024 * 1024`), dans un conteneur où `flutter test` est bloqué par l'absence de `clang`. Une correction coordonnée (code + test unitaire) est recommandée sur poste complet.

---

## 4. Paramètres de profils réellement configurés dans le code (`lib/services/network_profile.dart`)

*(Ce sont des **plafonds et réglages configurés**, pas des mesures réseau réelles.)*

| Profil | Opus `maxAverageBitrate` | `medium` / `min` | `maxPlaybackRate` | `ptime` configuré | Appliqué aujourd'hui en LiveKit ? |
|---|---|---|---|---|---|
| `extremeEconomy` | `12 kbps` | `12` / `12 kbps` | `16 kHz` | `60 ms` | Partiel (`maxBitrate` + `dtx` transmis ; `ptime` non forcé) |
| `dataSaver` | `16 kbps` | `14` / `12 kbps` | `16 kHz` | `40 ms` | Partiel (`maxBitrate` + `dtx` transmis ; `ptime` non forcé) |
| `balanced` | `24 kbps` | `18` / `14 kbps` | `24 kHz` | `20 ms` (défaut) | Partiel (`maxBitrate` + `dtx` transmis) |
| `highQuality` | `36 kbps` | `28` / `20 kbps` | `48 kHz` | `20 ms` (défaut) | Partiel (`maxBitrate` + `dtx` transmis) |

---

## 5. Protocole prêt à exécuter sur Android réel (4G/5G et Wi-Fi)

Une fois l'endpoint HTTPS public de jetons actif :

1. Installer un build `--release` sur un téléphone Android physique (avec `adb` connecté).
2. Relever le compteur UID initial (`PlatformNetworkStats.readUidCounters()` ou `adb shell dumpsys netstats`).
3. Réaliser **trois scénarios distincts de 3 minutes chacun** pour **chaque modèle** (`gemini-4-live` puis `gemini-3.8-live`) :
   - **Silence total** (micro ouvert, personne ne parle) → valide l'efficacité réelle de `usedtx=1`.
   - **Conversation continue** (questions/réponses alternées).
   - **Micro muet (`stopAudioCaptureOnMute: true`)** pendant écoute de l'assistant.
4. Enregistrer pour chaque scénario :
   - `deltaRxBytes` / `deltaTxBytes` OS (`TrafficStats.UID`), exprimés en **`Mo` (`10^6`)** et **`Mio` (`2^20`)**.
   - `bytesSent` / `bytesReceived` RTP (`getStats()`).
   - Écart OS − RTP (overhead réel IP/UDP/TCP/TLS/ICE/DTLS/retransmissions).
   - Codec et paramètres SDP effectivement négociés (vérifier si `usedtx=1` a survécu à la collision PT 111).
   - Comparaison **Wi-Fi vs 4G/5G**.

---

## Mise à jour — Finalisation technique (26 décembre 2026)

- **Incohérence d'unité corrigée** dans `lib/services/bandwidth_meter.dart` :
  - Convention principale SI décimale (`B`, `KB`, `MB`, base `1 000`) : `1 000 000 B → 1.00 MB`.
  - Helper binaire IEC explicite (`B`, `KiB`, `MiB`, base `1 024`) : `1 048 576 B → 1.00 MiB`.
  - Labels RFC 7692 alignés (`4 KiB`, `32 KiB`) dans `ws_transport_connector.dart`.
- **Panneau développeur enrichi** (`settings_screen.dart`) : ajout de `Conso est. / heure (MB/h)`, `Total (MB / MiB)` et `OS TrafficStats (UID)` (`PlatformNetworkStats.readUidCounters()`).
- Tests unitaires mis à jour dans `test/bandwidth_meter_test.dart` et `test/network_optimization_test.dart` (`flutter test` reste bloqué dans ce conteneur faute de `clang`).
