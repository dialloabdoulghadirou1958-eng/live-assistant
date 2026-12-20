# Live Assistant — direction visuelle « Instrument »

## Intention

Remplacer le vocabulaire « assistant IA générique » (aurore animée, verre
dépoli, dégradés violet→cyan, orbe lumineuse, glow, cartes à 24 px) par une
identité d'**instrument audio de précision** : papier chaud, encre, un seul
accent vermillon, typographie éditoriale, filets fins, commandes mates.

L'application doit donner l'impression d'un objet fabriqué, pas d'un template.
Aucune logique de session, d'audio ou de clé n'est modifiée.

## Objectifs

- Une identité immédiatement reconnaissable, loin des codes « AI app ».
- Une hiérarchie typographique forte : serif éditorial, sans humaniste, mono
  technique.
- Parité clair / sombre, contrastes accessibles, cibles tactiles ≥ 48 dp.
- Moins d'effets, mieux réglés : mouvement court, utile, désactivable.
- Conserver les 33 tests et l'architecture existante.

## Non-objectifs

- Aucune nouvelle fonctionnalité (pas de minuteur, pas d'historique, pas de
  réglage audio supplémentaire).
- Aucun changement de modèle, de backend, de clé API ou de pipeline audio.
- Aucune dépendance UI lourde (pas de package de thème, pas de Google Fonts
  au runtime).

## Anti-objectifs

- Glassmorphism, `BackdropFilter`, dégradés décoratifs, halos, ombres portées.
- Violet / indigo / cyan « IA ».
- Coins arrondis à 24–28 px partout, cartes flottantes, pilules omniprésentes.
- Emojis comme icônes, animations permanentes sans lien avec l'audio.

## Contraintes

- Flutter 3.50.1, imports `package:material_ui/material_ui.dart`.
- Interface en français, ton direct et calme.
- `flutter test` ne doit jamais exiger une vraie clé API.
- Polices embarquées dans `assets/fonts/` (OFL), pas de téléchargement runtime.
- Le mode réduit (`MediaQuery.disableAnimationsOf`) supprime les animations
  non essentielles.

## Système de design

### Couleurs

Clair :

| Token | Valeur | Usage |
|---|---|---|
| `paper` | `#F1ECE3` | fond |
| `surface` | `#FAF7F1` | champs, feuilles |
| `ink` | `#171512` | texte principal |
| `inkSoft` | `#5E574D` | texte secondaire |
| `line` | `#D5CCBE` | filets 1 px |
| `lineStrong` | `#B7AC9C` | séparateurs actifs |
| `accent` | `#C8431B` | signal, action, Gemini |
| `onAccent` | `#FFF8F0` | texte sur accent |
| `accentSoft` | `#F3D9CF` | fonds teintés |
| `error` | `#A32A1E` | erreurs |
| `micFill` | `#1B1916` | touche micro au repos |
| `onMic` | `#F5EFE4` | icône micro au repos |

Sombre :

| Token | Valeur | Usage |
|---|---|---|
| `paper` | `#151310` | fond |
| `surface` | `#1D1A16` | champs, feuilles |
| `ink` | `#F2EBDF` | texte principal |
| `inkSoft` | `#A79C8C` | texte secondaire |
| `line` | `#353029` | filets 1 px |
| `lineStrong` | `#4A4339` | séparateurs actifs |
| `accent` | `#FF6B3D` | signal, action, Gemini |
| `onAccent` | `#1B0D07` | texte sur accent |
| `accentSoft` | `#3A1E15` | fonds teintés |
| `error` | `#FF8A75` | erreurs |
| `micFill` | `#F2EBDF` | touche micro au repos |
| `onMic` | `#171512` | icône micro au repos |

Le `ColorScheme` Material est dérivé de ces tokens (primary = accent,
surface = paper, onSurface = ink, outline = line) pour que les widgets
Material restent cohérents.

### Typographie

IBM Plex, trois rôles :

- **Serif** (`IBMPlexSerif`) : titres d'écran, « Parlez. », chiffres clés.
  Regular 400, SemiBold 600.
- **Sans** (`IBMPlexSans`) : corps, champs, boutons, navigation.
  Regular 400, Medium 500, SemiBold 600.
- **Mono** (`IBMPlexMono`) : labels, états, métadonnées, modèle.
  Regular 400, Medium 500, uppercase, `letterSpacing` 1.2–2.0.

Échelle :

| Rôle | Style |
|---|---|
| `displayLarge` | Serif 56 / 1.0, tracking −1.5 |
| `displayMedium` | Serif 44 / 1.05, tracking −1.0 |
| `headlineLarge` | Serif 34 / 1.1 |
| `headlineMedium` | Serif 28 / 1.15 |
| `titleLarge` | Sans 20 / 1.2 SemiBold |
| `titleMedium` | Sans 16 / 1.3 SemiBold |
| `bodyLarge` | Sans 16 / 1.5 |
| `bodyMedium` | Sans 14.5 / 1.5 |
| `labelLarge` | Sans 14 / 1.2 SemiBold |
| `labelSmall` | Mono 10.5 / 1.2 Medium, tracking 1.4 |

### Espacement, formes, profondeur

- Rythme 4 / 8 ; gouttière 20 mobile, 32 large ; sections 32.
- Rayons : champs et boutons 8, cartes/feuilles 12, bottom sheet 16.
- Aucune ombre, aucun flou, aucun dégradé. La profondeur vient des filets
  et du contraste, pas de l'élévation.
- Fond : `PaperBackground` = couleur papier + grain déterministe très léger
  (points à 2–3 % d'opacité, `RepaintBoundary`, jamais repeint).

### Mouvement

- `fast` 160 ms, `medium` 240 ms, `slow` 400 ms, `page` 320 ms.
- Courbes : `easeOutCubic` partout ; pas de rebond, pas de rotation.
- Transition de page : fondu + glissement vertical 12 px.
- Entrées échelonnées : 45 ms, fondu + 12 px.
- Micro : anneau qui respire lentement au repos, échelle pilotée par le RMS
  réel en écoute, compression 0,97 à l'appui. Aucun ripple, aucun glow.
- Pastille d'état : point qui pulse doucement en écoute, statique sinon.
- Réduction de mouvement : toutes les boucles s'arrêtent, les états restent
  lisibles.

### Iconographie

Material Icons outlined uniquement, 20–22 px, trait cohérent. Micro :
`Icons.mic_none` au repos, `Icons.stop` en écoute. Réglages : `Icons.tune`.
Envoyer : `Icons.arrow_upward`. Supprimer : `Icons.delete_outline`.
Visibilité : `Icons.visibility_off_outlined` / `Icons.visibility_outlined`.

## Écrans

### Onboarding — clé API

- `PaperBackground`, pas d'orbe.
- Large (≥ 720 px) : deux colonnes. Gauche éditoriale : kicker mono
  `LIVE ASSISTANT · V1.0`, serif `Parlez.\nGemini écoute.` (56 px), paragraphe
  court, pied mono `GOOGLE GEMINI LIVE · gemini-3.8-live`. Droite : formulaire
  sur `surface`, filet 1 px, rayon 12.
- Mobile : une colonne, serif `Parlez.` (44 px), formulaire dessous.
- Champ clé : label mono `CLÉ API GEMINI`, style souligné, hint `AIza…`,
  bouton visibilité (test existant), note de sécurité avec `lock_outline`.
- Bouton `Commencer` plein, encre sur papier, 52 px, rayon 8 ; chargement
  intégré.
- Lien `Obtenir une clé sur aistudio.google.com/apikey` en mono 10.5.

### Accueil

- En-tête 64 px : carré accent 6 px + `LIVE ASSISTANT` mono 11 tracking 2,
  puis `Icons.tune` 48 dp. Filet 1 px.
- Ligne d'état : `● EN ÉCOUTE` / `○ DÉCONNECTÉ` à gauche (mono 10.5), à
  droite `GEMINI 3.8 LIVE` (mono 10.5, `inkSoft`).
- Transcript : journal éditorial, pas de bulles. Chaque entrée :
  label mono (`VOUS` en `inkSoft`, `GEMINI` en `accent`) + heure mono 9.5,
  texte sans 15.5 / 1.5, filet 1 px en bas, 18 px d'espace.
- Vide : kicker mono `CONVERSATION VOCALE · FRANÇAIS`, serif `Parlez.`
  (48 px), corps `Gemini vous écoute et vous répond en temps réel.`
- Bandeau signal : 56 px, sans carte, ligne de base 1 px. Trace micro en
  encre, trace sortie en accent, 1,5 px, sans remplissage. Au repos : ligne
  plate + graduations discrètes.
- Barre de saisie : filet haut, champ sans fond, hint `Écrire à Gemini…`,
  bouton flèche 48 dp (accent actif, `line` inactif).
- Dock micro : touche 104 px, anneau 1 px à 8 px, label mono sous la touche.
  Repos : encre / papier. Écoute : accent / `onAccent`. Connexion : anneau
  accent + progression fine.
- Erreur : rectangle `accentSoft` / `error`, filet 1 px, rayon 8, texte 13,
  fermeture 48 dp. Pas de verre.

### Paramètres

- AppBar plate, titre sans 18 SemiBold, filet bas.
- Sections numérotées `01 — CLÉ API`, `02 — VOIX`, etc. : numéro en accent,
  titre en mono 10.5 tracking 1.4, `inkSoft`.
- Lignes plates, 56 px minimum, filet 1 px, valeur à droite en mono 11.
- Clé : champ souligné, boutons `Enregistrer et tester` (plein) et supprimer
  (contour), feedback 12.5.
- Voix / langue : bottom sheet papier, titre serif 22, lignes avec filet,
  coche `Icons.check` accent.
- Modèle : ligne `gemini-3.8-live` en mono 12 + point accent, sous-titre sans.
- Instruction système : champ multiligne `surface`, filet 1 px, rayon 8,
  bouton `Appliquer` contour.
- Thème : segments 3 colonnes, filet 1 px, sélection encre / papier.
- À propos : corps 12.5 `inkSoft`.

## Accessibilité

- Texte normal ≥ 4,5:1 ; texte large et éléments non textuels ≥ 3:1.
- Cibles tactiles ≥ 48 × 48 dp, y compris les icônes.
- `Semantics` sur le micro (démarrer / arrêter), tooltips sur les icônes.
- Ordre de focus = ordre visuel ; champs avec label et message d'erreur.
- Réduction de mouvement respectée ; pas d'information portée par la couleur
  seule (labels texte + icônes).

## Tests et vérification

- Mettre à jour `test/widgets_test.dart` pour les nouveaux noms de widgets
  (`StatusLine`, `TranscriptEntry`) et conserver les assertions de contenu.
- `flutter analyze` : aucun problème.
- `dart format` : aucun changement.
- Suite complète dans la copie de test temporaire (soloud remplacé par un
  stub) : 33/33.
- `flutter run -d chrome --web-port=5599` : HTTP 200, titre « Live Assistant »,
  polices servies, aucune erreur console visible.

## Risques

- Les polices embarquées ajoutent ~1,4 Mo ; acceptable pour une application
  personnelle.
- Le rendu des polices peut varier légèrement entre Chrome et Android ; les
  métriques Plex sont stables.
- Aucune vérification matérielle (micro / haut-parleur) possible sur ce poste.
