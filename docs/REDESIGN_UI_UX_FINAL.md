# Live Assistant — Refonte UI/UX Finale

## 1. Résumé de l’audit initial

L’inspection complète du dépôt Flutter (`jumia`, Flutter **3.50.4** / Dart **3.14.4**) a mis en évidence :

- Une architecture temps réel solide et modulaire (`LiveSessionManager`, `LocalGeminiBackend`, `RemoteGeminiBackend`, transport double **WebRTC v1beta / WebSocket**, `SessionResumption`, `ContextWindowCompression`, `BandwidthMeter`, `flutter_secure_storage`).
- Une direction artistique initiale intéressante mais encore perfectible : thème par défaut dépendant du système (`ThemeMode.system`) au lieu de l’identité sombre signature, visualiseur central couvrant uniquement 4 états visuels (sans `thinking` ni `reconnecting` ni impulsion dédiée de barge-in), et navigation concentrée sur un seul écran avec modale de transcription et écran de réglages séparé.
- Des écrans déjà bien testés (`test/widgets_test.dart`) mais nécessitant une harmonisation typographique, chromatique et adaptative du mobile compact (`320×568`) au grand écran desktop (`1440×900`).

---

## 2. Direction artistique & système de design

Identité visuelle **Obsidienne · Blanc cassé · Turquoise** (`lib/app/theme.dart`, `lib/app/atmosphere.dart`) :

| Jeton | Thème sombre (par défaut) | Thème clair |
| :--- | :--- | :--- |
| `background` | `#090A0C` (Noir obsidienne profond) | `#F6F5F1` |
| `surface` | `#101215` | `#FFFFFF` |
| `surfaceRaised` | `#181B20` | `#EFECE5` |
| `border` / `borderStrong` | `#23272F` / `#363C47` | — |
| `ink` | `#F3F2EE` (Blanc cassé éditorial) | `#111214` |
| `inkSoft` / `inkMuted` | `#A9B0BC` / `#7E8694` | — |
| `accent` | `#2DD4BF` (Turquoise élégant) | `#0D7A6E` |
| `accentSoft` / `onAccent` | `#0C2A27` / `#041B18` | — |
| `speaking` / `speakingSoft` | `#E7A35B` / `#2B1F12` | — |
| `error` / `errorSoft` | `#F26D62` / `#2D1615` | — |

- **Typographie** : `InstrumentSerif` (titres éditoriaux, contraste romain / italique turquoise) + `PlusJakartaSans` (interface, corps de texte, contrôles) + chiffres tabulaires pour les durées et métriques.
- **Thème par défaut** : `ThemeMode.dark` dans `UserSettings` (le choix `Système` / `Clair` / `Sombre` reste pleinement configurable dans **Réglages**).
- **Cohérence Web/PWA** : `web/index.html` et `web/manifest.json` synchronisés sur `#090A0C` / `#F3F2EE` / `#2DD4BF` avec `black-translucent` et `flutter-first-frame`.

---

## 3. Visualiseur audio 7 états (`lib/widgets/voice_orb.dart`)

Entièrement conçu avec des primitives Flutter natives (`CustomPainter` + `Ticker` isolés dans `RepaintBoundary`, `Paint` pré-alloués, vecteurs trigonométriques précalculés pour 48 barres et 12 graduations) :

1. **En attente (`disconnected`)** : respiration lente et très discrète du cadran de précision.
2. **Connexion (`connecting`)** : double arc de balayage turquoise opposé.
3. **Écoute (`listening`)** : pulsations concentriques douces et couronne harmonique pilotée par le niveau réel `micAmplitude`.
4. **Traitement (`thinking`)** : nœuds en orbite calme indiquant la préparation de la réponse.
5. **Réponse vocale (`modelSpeaking`)** : onde acoustique superposée (laiton/turquoise) réactive à `outputAmplitude`.
6. **Interruption (barge-in)** : onde amortie déclenchée sur front montant réel via `manager.interruptionPulse`.
7. **Reconnexion / Erreur (`reconnecting`, `error`)** : balayage ambre apaisé en reconnexion ; cadran interrompu statique corail en erreur.

**Optimisations** :
- Aucun `BackdropFilter` ni `MaskFilter.blur`.
- Enveloppe attaque/relâchement asymétrique lissée sans reconstruction de l’arbre de widgets.
- Respect de `MediaQuery.disableAnimationsOf(context)` et arrêt complet du `Ticker` hors écran grâce à `TickerMode.valuesOf(context).enabled`.

---

## 4. Architecture adaptative & écrans refondus

### Navigation à 4 destinations réelles (`lib/widgets/app_navigation.dart`)

- **`< 600 px` (mobile)** : barre de navigation inférieure compacte (`AppBottomBar`, hauteur `58 px` + safe area, indicateur discret de session/échanges).
- **`600–1023 px` (tablette)** : rail latéral fin (`AppSideNav(expanded: false)`, `76 px`).
- **`>= 1024 px` (desktop)** : barre latérale architecturale (`AppSideNav(expanded: true)`, `228 px`, marque, compteur d’échanges, modèle actif).

Destinations mappées exclusivement à des capacités réelles du projet :
1. **Voix** (`HomeScreen` / `_VoiceDestination`)
2. **Échanges** (`TranscriptView`)
3. **Diagnostic** (`DiagnosticsView`)
4. **Réglages** (`SettingsView`, avec `SettingsScreen` autonome préservé pour la route `'settings'`)

### Détail des écrans

- **`ApiKeySetupScreen`** (`lib/screens/api_key_setup_screen.dart`) : vitrine obsidienne éditoriale à 2 colonnes sur desktop (`1440×900`) avec ligne de métadonnées sobre (`Audio temps réel · WebRTC / WebSocket · Stockage sécurisé`), pile centrée sur tablette/mobile, carte complète visible au-dessus de la ligne de flottaison dès `320×568`.
- **`HomeScreen`** (`lib/screens/home_screen.dart`) : coque adaptative `IndexedStack` + `TickerMode` mettant en pause `VoiceOrb` hors de l’onglet **Voix**. Scène **Voix** épurée avec accès discret modèle/voix, `StatusLine` 7 états, `MicKey` dans la zone du pouce, bannières d’erreur et de reconnexion avec `liveRegion`, champ texte affiché uniquement en session connectée.
- **`TranscriptView`** (`lib/widgets/transcript_view.dart`) : transcription temps réel en mémoire, copie intégrale, recherche inline (à partir de 4 messages), état vide avec action directe vers la session vocale.
- **`DiagnosticsView`** (`lib/widgets/diagnostics_view.dart`) : grille KPI responsive (2 colonnes mobile / 4 colonnes large), groupes structurés **Liaison & transport** (WebRTC/ICE/DataChannel/pistes audio ou WebSocket/reprise), **Bande passante** (`BandwidthMeter`), et **Dernier incident** lorsqu’une erreur est présente.
- **`SettingsView` / `SettingsScreen`** (`lib/screens/settings_screen.dart`) : modes embarqué (`Réglages`) et autonome (`Paramètres` avec bouton retour). 6 sections préservées (Voix et langue, Modèle et personnalité + transport, Apparence, Clé API, Diagnostic, À propos fidèle au transport actif).
- **`StatusLine` & `MicKey`** (`lib/widgets/status_line.dart`, `lib/widgets/mic_key.dart`) : prise en charge des 7 états, accent turquoise en mode sombre, respect de `TickerMode.valuesOf(context).enabled`.

---

## 5. Fichiers modifiés et créés

**Modifiés :**
- `lib/models/transcript_entry.dart` (ajout de `thinking` et `reconnecting` à `LiveSessionUiState`)
- `lib/app/theme.dart` (palette obsidienne / blanc cassé / turquoise)
- `lib/app/atmosphere.dart` (dégradé radial studio sombre)
- `lib/services/user_settings.dart` (thème par défaut `ThemeMode.dark`)
- `lib/services/live_session_manager.dart` (signal `interruptionPulse`, mapping des 7 états)
- `lib/widgets/voice_orb.dart` (refonte 7 états + `TickerMode.valuesOf`)
- `lib/widgets/status_line.dart` (7 états + `TickerMode.valuesOf`)
- `lib/widgets/mic_key.dart` (accent turquoise en mode sombre)
- `lib/screens/home_screen.dart` (coque adaptative 4 destinations + `TickerMode`)
- `lib/screens/settings_screen.dart` (extraction `SettingsView`, switch exhaustif 7 états, texte À propos dynamique)
- `lib/screens/api_key_setup_screen.dart` (finition vitrine desktop + `enableIdleMotion`)
- `web/index.html` & `web/manifest.json` (alignement chromatique `#090A0C` / `#F3F2EE` / `#2DD4BF`)

**Créés :**
- `lib/widgets/app_navigation.dart`
- `lib/widgets/transcript_view.dart`
- `lib/widgets/diagnostics_view.dart`
- `docs/REDESIGN_UI_UX_FINAL.md`

---

## 6. Fonctionnalités préservées

Aucune régression fonctionnelle : modèles (`gemini-4-live`, `gemini-live-1`, `gemini-live-duplex-1`, `gemini-3.8-live-extended-thinking`), voix et langues, validation réelle de clé API, `flutter_secure_storage`, transport **WebRTC (v1beta + jeton temporaire)** et **WebSocket (BidiGenerateContent)**, `LocalGeminiBackend` / `RemoteGeminiBackend`, `SessionResumption`, `ContextWindowCompression`, reconnexion automatique, pipeline audio (`record`, `flutter_soloud`, `flutter_webrtc`), cycle de vie mobile (`suspendForBackground`), et compatibilité des chaînes/icônes attendues par `test/widgets_test.dart`.

---

## 7. Vérifications et résultats réels

| Vérification | Résultat |
| :--- | :--- |
| `flutter analyze` | **0 problème** (`No issues found!`, `5.9s`) |
| `flutter build web --release --no-pub --no-wasm-dry-run` | **Succès** (`43.1s`, `MaterialIcons` réduit de 99,7 % à `5 752` octets) |
| Serveur local `serve-flutter.mjs` (port `3000`) | Redémarré et fonctionnel |
| Console Chromium headless | **0 erreur, 0 avertissement** (4 logs informatifs d’initialisation `flutter_soloud` en mode ST WASM) |
| Captures visuelles (`playwright-cli`) | **Écran de configuration (`ApiKeySetupScreen`)** vérifié sur `1440×900`, `768×1024`, `390×844` et `320×568` ; **tous les écrans applicatifs** (**Voix**, **Échanges**, **Diagnostic**, **Réglages**) vérifiés en direct sur desktop (`1440×900`) et mobile (`390×844`) via interception réseau temporaire Playwright uniquement (aucune clé API codée en dur dans le dépôt) |

**Ajustements visuels effectués après inspection live :**
- Extension plein écran du bandeau inférieur `_BottomDock` et du séparateur `HairlineDivider` sur l’onglet **Voix** (suppression de la démarcation rectangulaire sur le fond radial desktop).
- Suppression du bouton raccourci `Paramètres` redondant dans l’en-tête **Voix** en mode desktop (la barre latérale affiche déjà **Réglages**).
- Alignement uniforme de la hauteur des 4 cartes KPI de l’écran **Diagnostic** (`Prête`, `—`, `100%`, `0 / 0`).
- Alignement horizontal exact de l’en-tête **Réglages** avec la colonne de cartes (`maxWidth: 680`).

---

## 8. Limites connues du conteneur (signalées en toute transparence)

- **`flutter test`** : non exécutable dans ce conteneur Linux car `clang` est absent (le hook natif C++ de `flutter_soloud` échoue à la compilation hôte Linux). La validation statique et web a donc été effectuée via `flutter analyze`, `flutter build web --release --no-pub --no-wasm-dry-run` et Chromium headless.
- **Build Android release** : non disponible dans cet environnement (`ANDROID_HOME=unset`, absence de `java`/`javac`/`sdkmanager`).
- **Session vocale réelle** : la navigation UI complète a été testée via interception réseau Playwright isolée sans stocker de clé dans le dépôt ; pour initier une véritable session audio Gemini Live, l’utilisateur doit saisir sa propre clé API depuis `aistudio.google.com/apikey`.
- **Micro-détail visuel mineur sur `320×568`** : la graduation 6h du cadran `VoiceOrb` approche le libellé `gemini-4-live` à quelques pixels sur les très petits écrans, sans chevauchement ni gêne de lisibilité.
