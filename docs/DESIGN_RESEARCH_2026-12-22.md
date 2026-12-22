# Recherche UX/UI & Direction Artistique — Live Assistant (« Diapason »)

**Date** : 22 décembre 2026  
**Cible prioritaire** : Android (avec cohérence Web et iOS)  
**Environnement technique vérifié (`pubspec.lock`)** : Flutter `>=3.47.0`, Dart `>=3.14.0 <4.0.0`, `material_ui 1.14.0`, `gemini_live 2026.12.20`, `record 7.2.0`, `flutter_soloud 5.6.1`, `flutter_secure_storage 11.2.0`, `flutter_lints 6.0.0`.

> **Transparence environnementale** : ce conteneur d'exécution ne dispose ni du SDK `flutter`/`dart` ni d'un dépôt `.git` initialisé. Les choix techniques s'appuient donc directement sur les versions verrouillées dans `pubspec.lock`, les API effectivement importées dans le dépôt (`package:material_ui/material_ui.dart`) et les documentations officielles consultées en ligne.

---

## 1. Documentations officielles consultées

### Flutter
- **Flutter UI & Widgets** — <https://docs.flutter.dev/ui> et <https://docs.flutter.dev/ui/widgets>
- **Adaptive & Responsive Design** — <https://docs.flutter.dev/ui/adaptive-responsive>  
  *Principes retenus* : approche *Abstract / Measure / Branch* via `LayoutBuilder` et `MediaQuery.sizeOf` plutôt que des largeurs figées ; adaptation fluide entre smartphones étroits (`320×640`), téléphones standards (`390×844`) et grands écrans / tablettes (`>= 900 dp` en composition 2 colonnes équilibrée).
- **Accessibility (A11y)** — <https://docs.flutter.dev/ui/accessibility>  
  *Principes retenus* : arbre sémantique complet (`Semantics` avec `liveRegion: true` sur les états de session, erreurs et reconnexions), `button: true` et `selected:` explicites, libellés français univoques sur chaque icône interactive, support clavier/focus (`FocusThemeData` visible), `MediaQuery.disableAnimationsOf(context)` respecté partout, et texte agrandi sans débordement (`TextScaler` borné proprement dans `main.dart`).
- **Animations & Performance** — <https://docs.flutter.dev/perf>  
  *Principes retenus* : isolation systématique des peintures animées dans `RepaintBoundary`, réutilisation des objets `Paint` dans `CustomPainter`, implémentation stricte de `shouldRepaint`, zéro `BackdropFilter` et zéro `MaskFilter.blur` plein écran pendant le streaming audio temps réel, arrêt complet des `Ticker` au repos pour préserver le thread raster (Impeller), la batterie et la stabilité audio PCM/SoLoud.

### Material Design 3 & Material 3 Expressive
- **Material 3 / Expressive** — <https://m3.material.io/> et <https://m3.material.io/components>  
  *Principes retenus* :
  - Hiérarchie typographique émotionnelle mais maîtrisée (contraste éditorial serif / sans).
  - Variantes de boutons claires selon le rôle fonctionnel (Primary, Secondary, Tonal, Outlined, Danger, IconButton) avec retours de pression nets et états complets (normal, survol, focus, pressé, sélectionné, désactivé, chargement, erreur).
  - Rayons de courbure imbriqués mathématiquement (`r_interne = r_externe - padding`) plutôt que des capsules uniformes partout.
  - Courbes de mouvement physiques rapides et amorties (pas de rebond artificiel) ; respect des transitions de page `PageTransitionsTheme`.
  - *Ce que nous n'implémentons pas aveuglément* : `material_ui 1.14.0` et la cible sans dépendance tierce supplémentaire ne requièrent ni la bibliothèque expérimentale des 35 formes polygonales (`graphics-shapes` / Compose M3 1.5), ni de morphing géométrique lourd sur GPU pendant la capture audio.

### Apple Human Interface Guidelines (standards de finition)
- **HIG** — <https://developer.apple.com/design/human-interface-guidelines/>  
  *Principes retenus* : clarté des contrôles (un seul point focal par écran), espaces négatifs généreux, hiérarchie par la graisse et l'opacité plutôt que par la multiplication de bordures/ombres, retour haptique léger (`HapticFeedback.lightImpact` / `mediumImpact`) synchronisé avec les actions vocales physiques, feuilles modales lisibles à poignée discrète, et groupement des réglages par fréquence d'usage.

### Android Design & Accessibility
- **Android Design & Accessibility** — <https://developer.android.com/design> et <https://developer.android.com/guide/topics/ui/accessibility>  
  *Principes retenus* :
  - Zones tactiles minimales **`48 × 48 dp`** sur tous les boutons interactifs (y compris icônes secondaires, fermeture de bannière, copie de message).
  - Contraste texte **WCAG AA `>= 4.5:1`** (texte courant) et **`>= 3.0:1`** (grands titres et éléments graphiques d'état).
  - Double encodage d'état (couleur **+** icône ou libellé explicite — jamais la couleur seule).
  - Mode *edge-to-edge* propre et respect de `SafeArea`.

### Google Fonts (polices embarquées hors ligne, SIL OFL 1.1)
- **Plus Jakarta Sans** (Regular 400, Medium 500, SemiBold 600, Bold 700) — géométrie neo-grotesque chaleureuse, grande hauteur d'x, excellente lisibilité sur écran mobile.
- **Instrument Serif** (Regular 400 & Italic) — serif éditorial raffiné, réservé avec parcimonie aux titres majeurs et moments calmes.
- **Chiffres tabulaires (`FontFeature.tabularFigures()`)** — activés via OpenType pour les durées de session, latences (`ms`), scores de stabilité et horodatages afin d'éviter tout saut de mise en page.
- Les fichiers `.ttf` sont **déjà embarqués** dans `assets/fonts/` (licence SIL OFL) : aucun téléchargement réseau requis au démarrage.

---

## 2. Étude comparative de produits de référence

| Produit | Ce qui fonctionne réellement | Leçon retenue pour Live Assistant |
|---|---|---|
| **ChatGPT (Voice)** | Clarté immédiate de l'écran vocal, absence de chrome inutile, transition nette entre parole et transcription. | Garder un centre de scène vocal épuré tout en offrant un accès direct à la transcription dans une feuille dédiée. |
| **Gemini** | Lisibilité instantanée de l'état multimodal (écoute vs réponse), fluidité de l'interaction temps réel. | Différencier radicalement l'état « écoute » (vert-de-gris acoustique) de l'état « réponse » (ambre studio). |
| **Claude** | Sérénité chromatique (papier chaud, encre charbon), typographie éditoriale posée, zéro effet « gadget IA ». | Remplacer l'esthétique violet/néon/aurore par une palette minérale intemporelle (albâtre / obsidienne / vert-de-gris / ambre). |
| **Linear** | Précision chirurgicale des alignements, bordures fines de `1 px`, hiérarchie claire, raccourcis sans bavardage. | Utiliser des surfaces plates à élévation unique avec filets `1 px`, sans dégradés de bordure ni halos flous. |
| **Notion** | Organisation logique de la hiérarchie documentaire, distinction nette entre titres, valeurs et aides contextuelles. | Réorganiser les paramètres selon la fréquence réelle d'utilisation (Voix → Modèle → Apparence → Clé → Diagnostics → À propos). |
| **Arc** | Personnalité assumée sans sacrifier la sobriété quotidienne, transitions rapides. | Créer un composant propriétaire fort (**Cœur acoustique Diapason**) et une marque géométrique originale (`BrandMark`). |
| **Spotify** | Immersion immédiate et contrôle principal évident à une main (zone du pouce). | Ancrer l'action vocale (`MicKey`) dans le tiers inférieur avec retour haptique et anneau de niveau réactif. |
| **Apple (Voice Memos / Siri)** | Finition physique des boutons, hiérarchie par l'espace, feedback tactile, états vides clairs. | Concevoir le bouton micro comme une touche mécanique calibrée (réaction à l'appui, annulation possible pendant la connexion). |
| **Raycast** | Efficacité, économie visuelle, tableaux techniques propres et chiffres alignés. | Présenter les diagnostics de session en grille lisible à chiffres tabulaires sans jargon inutile ni badges superflus. |

---

## 3. Audit de l'interface précédente (« Éclat »)

Problèmes majeurs identifiés dans le code existant (`lib/app/*`, `lib/widgets/*`, `lib/screens/*`) :

1. **Esthétique IA générique** : fond nuit indigo/lilas `#060816`, dégradé cyan → periwinkle → rose partout, poussière d'étoiles et étoiles à quatre branches (`_sparkle`) décoratives.
2. **Coût GPU incompatible avec l'audio temps réel** :
   - `AuroraBackdrop` animait un `Ticker` plein écran à 60 fps avec trois chemins `MaskFilter.blur(sigma: 22..40)` et des instruments orbitaux en rotation constante.
   - `AuroraPanel` appliquait `BackdropFilter(sigmaX: 26, sigmaY: 26)` sur le dock inférieur, le composeur et le formulaire de clé.
   - `GradientButton` faisait tourner indéfiniment un balayage lumineux (`_sheen.repeat()`), même à l'état statique.
   - `VoiceOrb` superposait 7 couches visuelles concurrentes (comètes elliptiques, astrolabe, 56 barres, couronne tournante, vagues, globe filaire, 7 étoiles scintillantes) et continuait de ticker à 60 fps même déconnecté.
3. **Inflation de badges et micro-étiquettes** : `_Kicker` encadré de deux traits dégradés, `_StatusBadge`, `_ModelChip`, `_InfoChip` en capsules bordées, points violets devant chaque section.
4. **Accessibilité perfectible** : certains boutons secondaires faisaient `42–44 dp` au lieu du minimum Android de `48 dp` ; `StatusLine` était enfermé dans une capsule à bordure arc-en-ciel ; aucune annulation claire pendant la connexion (`MicKey` désactivé pendant `connecting`).
5. **Expérience de conversation incomplète** : `LiveSessionManager.transcripts` enregistrait bien les tours utilisateur/modèle, mais l'interface ne proposait aucun accès pour consulter ou copier la transcription.

---

## 4. Décisions clés de la refonte « Diapason »

1. **Palette minérale signature** : Albâtre chaud `#F7F6F3` (clair) / Obsidienne mate `#0E0F10` (sombre), accent **Vert-de-gris acoustique** (`#0E6B5E` / `#3AB8A4`) pour l'écoute et les actions principales, **Ambre studio** (`#9E4B15` / `#E69148`) exclusivement lorsque Gemini parle, **Vermillon** (`#B42318` / `#F06A5E`) pour l'arrêt/erreur. Contrastes AA/AAA vérifiés.
2. **Zéro surcharge GPU au repos et en session** : fond statique `StudioBackdrop`, zéro `BackdropFilter`, zéro `MaskFilter.blur` de fond, zéro reflet infini sur les boutons, `Ticker` de `VoiceOrb` actif uniquement pendant `connecting` / `listening` / `modelSpeaking`.
3. **Cœur acoustique propriétaire (`VoiceOrb`)** : membrane radiale épurée à 36 barres harmoniques et noyau satiné qui réagissent physiquement à l'amplitude PCM réelle (`micAmplitude` / `outputAmplitude`), avec des silhouettes immédiatement distinctes selon les 5 états.
4. **Bouton micro tactile (`MicKey`)** : touche physique de `68 dp` (repos) / `58 dp` (live), anneau d'amplitude discret, retour haptique, et possibilité d'**annuler une connexion en cours**.
5. **Transcription à la demande (`TranscriptSheet`)** : la scène vocale reste sereine et centrée, mais un bouton discret en en-tête ouvre l'historique en direct avec texte sélectionnable, copie en un geste et état vide soigné.
6. **Paramètres réorganisés** : hiérarchie orientée utilisateur (*Voix et langue → Modèle et personnalité → Apparence → Clé API → Diagnostics de session → À propos*), avec bouton « Réinitialiser » pour l'instruction système et suppression confirmée de la clé.
