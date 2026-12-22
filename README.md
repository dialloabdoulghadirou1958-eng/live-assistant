# Live Assistant

Application personnelle Flutter de conversation vocale temps réel avec
**Google Gemini Live** (`gemini-3.8-live`), directement depuis l'appareil :
**aucun backend personnel** (ni serveur, ni Firebase, ni Supabase, ni proxy).
Le téléphone parle au WebSocket officiel Google `BidiGenerateContent` via le
package `gemini_live` 2026.12.20.

## Fonctionnement

1. Au premier lancement, l'écran de configuration demande la clé API Gemini.
   Elle est validée par une vraie requête Google
   (`GET /v1beta/models`, clé rejetée si Google ne répond pas 200), puis
   stockée uniquement dans `flutter_secure_storage`.
2. L'écran principal affiche l'état de connexion, la visualisation audio
   (niveaux RMS réels du micro et de la réponse), les transcriptions
   (paroles de l'utilisateur et réponses de Gemini, transcriptions officielles
   de l'API) et la zone de saisie texte.
3. Le bouton micro ouvre la session Live : le micro capture du PCM 16 bits /
   16 kHz / mono (`record`, annulation d'écho et suppression de bruit
   demandées). `PcmFrameAssembler` normalise les tailles de callbacks natives
   en trames strictes de 40 ms (1 280 octets) sans modifier les échantillons.
   Gemini répond en PCM 24 kHz / mono lu via un buffer continu SoLoud
   (`flutter_soloud`), préchauffé pendant l'ouverture du WebSocket avec un
   seuil de buffering de 180 ms et une limite de 3 secondes.
4. **Interruption (barge-in)** : quand Gemini détecte que vous parlez
   par-dessus sa réponse, l'événement `interrupted` vide immédiatement la
   file de lecture (une seule fois par interruption) et les fragments audio
   de la réponse annulée encore en transit sont ignorés.
5. La reprise de session est activée pour conserver le contexte après une
   coupure. Le démarrage réessaie jusqu'à 6 fois (500 ms, 1, 2, 4 puis 8 s).
   Après établissement, le contrôleur applique aussi une reconnexion
   exponentielle avec 6 tentatives, un plafond à 8 s et le traitement de
   `GoAway`/fermetures anormales. Les métriques de connexion (latence
   d'établissement, première réponse audio et récupération) sont exposées par
   le gestionnaire. Les blocs micro émis pendant une coupure ne sont pas
   rejoués : le SDK actuel ne gère pas leur relecture avec index d'accusé de
   réception. Quand l'application passe en arrière-plan, la session et le
   micro sont arrêtés proprement (Android suspend le micro dans ce cas).

## Interface « Éclat »

La direction visuelle est une horlogerie céleste : nuit cosmique en sombre,
porcelaine lilas en clair et dégradés auroraux statiques. Le fond ne lance
aucune animation permanente afin de préserver le budget de rendu pendant
les conversations vocales.

- **Palette** : fond `#F4F2FC`, encre `#16132E`, prisme cyan → périanthère →
  rose en clair ; fond `#060816`, encre `#F5F3FF`, même prisme réchauffé en
  or quand Gemini répond en sombre.
- **Typographie** : Instrument Serif (titres éditoriaux), Plus Jakarta Sans
  (texte courant), embarquées dans `assets/fonts/` sous licence SIL OFL.
  Aucun téléchargement de police à l'exécution.
- **Accueil** : orbe-audio spectrale (astrolabe, couronne de barres radiales,
  comètes orbitales, sphère de lumière liquide) qui réagit aux amplitudes
  RMS réelles du micro et de la sortie ; pastille d'état en mini-spectre ;
  transcript en bulles holographiques (vous) et verre prismatique (Gemini) ;
  touche micro en astrolabe lumineux et composeur en verre dépoli.
- **Performance** : fond statique sans ticker ; orbe immobile au repos,
  animé uniquement pendant une session et plafonné à environ 30 images/s ;
  32 graduations et 32 barres au lieu de 52/56 ; aucune animation de fond
  permanente pendant la lecture audio. Les trames micro sont régulières et
  bit-exactes, sans rééchantillonnage ni quantification supplémentaire.

## Paramètres

- Clé API : saisie masquée/visible, test réel auprès de Google, modification,
  suppression (dialogue de confirmation).
- Voix : 8 voix prédéfinies supportées par le modèle (Puck, Charon, Kore,
  Fenrir, Aoede, Leda, Orus, Zephyr).
- Langue : conditionnement vocal (`speech_config.language_code`, supporté par
  `gemini-3.8-live`) et indice de transcription — français par défaut.
- Modèle : `gemini-3.8-live` par défaut ; `gemini-4-live` reste disponible
  comme option de compatibilité.
- Instruction système personnalisable (français par défaut).
- Thème clair / sombre / système.

## Réseau et compression audio

Google Live API (`BidiGenerateContent`) attend actuellement du PCM linéaire
16 bits à 16 kHz mono en entrée et renvoie du PCM 16 bits à 24 kHz mono.
Google a confirmé publiquement le 17 décembre 2026 qu'aucun codec d'entrée
audio compressé n'est pris en charge pour ce flux Live.

L'application n'encode donc pas en Opus/AAC (avec perte), FLAC ou ZIP avant
l'envoi : ces formats ne sont pas des payloads audio décodables par l'API Live.
Compresser puis décompresser sur le téléphone avant l'envoi ne réduirait pas
le trafic réseau. Le cadrage PCM 40 ms préserve exactement les octets capturés
et améliore la régularité, mais **ne réduit pas la quantité de données**.

La reprise de session est activée en mode non transparent. Le SDK maintient
le handle et restaure le contexte, mais l'application ne rejoue pas encore les
trames PCM envoyées juste avant la coupure. Le mode transparent de Google
nécessite un suivi des index de messages et la relecture de ceux non confirmés ;
ce chemin n'est pas exposé par le contrôleur Dart actuel.

Une compression sans perte qui économise réellement de la bande passante
nécessiterait un relais personnalisé entre le téléphone et Google : le client
enverrait un format compressé privé au relais, lequel le décompresserait avant
de transmettre du PCM à Google. Ce projet n'a pas ce relais et conserve
volontairement son architecture sans backend. Aucun compromis de qualité ou
fausse économie de données n'a donc été introduit.

La reprise de session implique aussi une conservation temporaire du contexte
par Google. La documentation Google indique une durée de conservation pouvant
aller jusqu'à 24 heures. Cette option n'est pas compatible avec une exigence
stricte de Zero Data Retention (ZDR) ; elle pourra être désactivée si cette
exigence est prioritaire.

## Sécurité de la clé

La clé reste sur l'appareil (`flutter_secure_storage`), n'est jamais écrite
dans le code source, les logs, ni `SharedPreferences`, et le validateur
l'envoie en en-tête `x-goog-api-key` (pas dans l'URL). Attention : une clé
éphémère intégrée à une application mobile est extractible par une personne
ayant accès à l'appareil ; cette application est strictement personnelle,
sans backend par choix assumé.

## Exécution

Chrome (validation rapide, micro du navigateur) :

```bash
flutter run -d chrome
```

Android (cible principale) :

```bash
flutter run -d <appareil>
```

Permissions Android déclarées : `INTERNET`, `RECORD_AUDIO`
(`android/app/src/main/AndroidManifest.xml`).

## Développement

```bash
flutter pub get
dart format .
flutter analyze
flutter test
```

> **Note Windows / `flutter_soloud` v5** : le plugin compile son moteur C++
> via les build hooks Dart. Sur un poste Windows, cela exige Visual Studio
> Build Tools (workload « C++ ») — y compris pour `flutter test`, Flutter
> construisant les assets natifs de toutes les dépendances. Sans compilateur
> C++, `flutter test` et les builds desktop Windows échouent dans le hook
> `flutter_soloud` (aucun test ne s'exécute). Les builds Android (NDK) et Web
> (Chrome) n'ont pas cette exigence.

## Architecture

```
lib/
  main.dart                     composition racine, thème, routage par présence de clé
  app/                          thème Éclat (tokens clair/sombre), fond auroral, mouvement
  models/transcript_entry.dart  états d'UI de la session
  services/
    secure_store.dart           abstraction du stockage sécurisé (+ impl. flutter_secure_storage)
    user_settings.dart          préférences + validateur réel de clé API
    live_audio_service.dart     contrat audio pur Dart (testable) + RMS PCM
    audio_service.dart          impl. record (micro) + flutter_soloud (lecture continue)
    live_connect_config.dart    setup BidiGenerateContent (reprise transparente, voix et langue)
    pcm_frame_assembler.dart    cadrage PCM bit-exact en trames de 40 ms
    live_session_manager.dart   cycle de vie de session, barge-in, rebuild sur changement de clé
  screens/                      configuration initiale, accueil, paramètres
  widgets/                      brand_mark, voice_orb, mic_key, status_line,
                                transcript_entry, gradient_button
assets/fonts/                   Instrument Serif + Plus Jakarta Sans (OFL)
test/                           états, erreur sans clé, cycle de clé, barge-in,
                                sérialisation de config, amplitude PCM, widgets
```

## Limites connues

- Le flux Live ne prend pas en charge l'audio compressé en entrée : le PCM
  est envoyé sans perte de qualité mais à son débit brut.
- Pas de vérification possible sans un appareil Android réel et une vraie clé
  API : le comportement micro/haut-parleur, l'annulation d'écho effective et
  l'acceptation du modèle par le serveur se valident sur l'appareil.
- Les sessions Live ont une durée/contexte limités côté Google ; la reprise
  de session du package prolonge, mais un retour au bouton micro peut être
  nécessaire sur les longues sessions.
- La transcription d'entrée suit la langue détectée ; `speech_config.language_code`
  conditionne la voix de sortie.
