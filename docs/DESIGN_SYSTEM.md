# Système de design « Diapason » — Live Assistant

**Version** : 2.0  
**Date** : 22 décembre 2026  
**Philosophie** : *Instrument acoustique contemporain* — précision, calme visuel, lisibilité immédiate et réactivité audio irréprochable.

---

## 1. Direction artistique

« Diapason » s'inspire des instruments de studio (Dieter Rams, Teenage Engineering) et de la clarté éditoriale contemporaine (Claude, Linear, Apple HIG).  
**Ce que le système refuse** :
- Dégradés violet/cyan/rose et fonds « espace cosmique ».
- Étoiles scintillantes, halos flous décoratifs et glassmorphisme lourd (`BackdropFilter`).
- Bordures en dégradé autour de chaque carte.
- Capsules (pills) décoratives autour de métadonnées statiques.
- Animations infinies gratuites (reflets qui balayent les boutons, astrolabes qui tournent à vide).

---

## 2. Système de couleurs (règle 60 / 30 / 10)

### Mode clair — *Atelier*
| Token | Hex | Rôle | Contraste vérifié |
|---|---|---|---|
| `background` | `#F7F6F3` | Toile principale (60 %) | Base |
| `surface` | `#FFFFFF` | Cartes, feuilles, surfaces élevées | Delta ~3 % vs fond |
| `surfaceRaised` | `#EFECE6` | Puits de saisie, rails segmentés | Base contrôles |
| `border` | `#E2DDD4` | Filet structurel `1 px` | Net et discret |
| `borderStrong` | `#C7BFB1` | Bordures d'accentuation / focus inactif | — |
| `ink` | `#141413` | Texte primaire | **~17,5:1** sur fond |
| `inkSoft` | `#52504B` | Texte secondaire | **~7,3:1** sur fond |
| `inkMuted` | `#69665F` | Légendes et métadonnées | **~5,2:1** sur fond (AA) |
| `accent` | `#0E6B5E` | Vert-de-gris acoustique (action, écoute) | **~6,3:1** sur blanc |
| `onAccent` | `#FFFFFF` | Texte/icône sur `accent` | **~6,3:1** |
| `accentSoft` | `#E3EFED` | Fond doux sélection / état écoute | — |
| `speaking` | `#9E4B15` | Ambre studio (Gemini parle) | **~5,5:1** sur fond |
| `speakingSoft` | `#F8ECE3` | Fond doux état réponse | — |
| `error` | `#B42318` | Vermillon (erreur, arrêt destructif) | **~6,1:1** sur fond |
| `errorSoft` | `#FCECEB` | Fond doux bannière erreur | — |
| `success` | `#0E6B5E` | Validation réussie (clé API vérifiée) | **~6,3:1** sur blanc |
| `successSoft` | `#E3EFED` | Fond doux confirmation | — |

### Mode sombre — *Obsidienne*
| Token | Hex | Rôle | Contraste vérifié |
|---|---|---|---|
| `background` | `#0E0F10` | Toile mate neutre (60 %) | Base |
| `surface` | `#17181A` | Surfaces principales | Delta ~5 % vs fond |
| `surfaceRaised` | `#222427` | Puits de saisie, rails segmentés | — |
| `border` | `#2C2F33` | Filet structurel `1 px` | — |
| `borderStrong` | `#40444B` | Bordures renforcées | — |
| `ink` | `#F2F1EE` | Texte primaire | **~16,8:1** sur fond |
| `inkSoft` | `#B0AEA8` | Texte secondaire | **~8,3:1** sur fond |
| `inkMuted` | `#8C8A83` | Légendes et métadonnées | **~5,3:1** sur fond (AA) |
| `accent` | `#3AB8A4` | Jade minéral (écoute, action) | **~8,5:1** sur fond |
| `onAccent` | `#071B18` | Texte/icône sur `accent` | **~8,8:1** |
| `accentSoft` | `#142E2A` | Fond doux sélection | — |
| `speaking` | `#E69148` | Ambre lumineux (Gemini parle) | **~7,2:1** sur fond |
| `speakingSoft` | `#2E2014` | Fond doux état réponse | — |
| `error` | `#F06A5E` | Corail vermillon (erreur/arrêt) | **~6,2:1** sur fond |
| `errorSoft` | `#331917` | Fond doux erreur | — |
| `success` | `#3AB8A4` | Validation réussie | **~8,5:1** sur fond |
| `successSoft` | `#142E2A` | Fond doux confirmation | — |

---

## 3. Typographie

Familles embarquées dans `assets/fonts/` (licence SIL OFL 1.1, zéro appel réseau) :
- **Éditoriale** : `InstrumentSerif` (400 & Italic) — grands titres d'accueil et d'en-têtes de feuilles.
- **Interface** : `PlusJakartaSans` (400, 500, 600, 700) — l'ensemble des commandes, corps de texte, libellés et listes.
- **Chiffres tabulaires** : `AppText.mono` applique `FontFeature.tabularFigures()` sur les durées de session, latences (`ms`), scores de stabilité et horodatages.

| Style | Famille | Taille / Hauteur | Graisse | Usage |
|---|---|---|---|---|
| `display` | `InstrumentSerif` | `54 / 0.98` | `w400` | Titre héro principal |
| `displayItalic` | `InstrumentSerif` | `54 / 1.00` | `w400 italic` | Accent éditorial unique |
| `headline` | `InstrumentSerif` | `30 / 1.08` | `w400` | Titres de feuilles et dialogues |
| `screenTitle` | `PlusJakartaSans` | `20 / 1.20` | `w600` | Titre d'en-tête d'écran |
| `sectionTitle` | `PlusJakartaSans` | `13 / 1.30` | `w600` | Titre de groupe en *Title Case* |
| `title` | `PlusJakartaSans` | `15 / 1.30` | `w600` | Ligne principale de réglage |
| `body` | `PlusJakartaSans` | `15 / 1.50` | `w400` | Corps de texte, transcriptions |
| `bodySmall` | `PlusJakartaSans` | `13 / 1.45` | `w400` | Descriptions secondaires |
| `label` | `PlusJakartaSans` | `13.5 / 1.30` | `w600` | Contrôles, onglets segmentés |
| `button` | `PlusJakartaSans` | `14.5 / 1.20` | `w600` | Boutons d'action |
| `caption` | `PlusJakartaSans` | `12 / 1.35` | `w500` | Métadonnées sans capsule (`·`) |
| `mono` | `PlusJakartaSans` | `13 / 1.35` | `w600` | Valeurs tabulaires (`ms`, `00:42`) |

---

## 4. Grille d'espacement, rayons et élévation

### Espacement (`AppSpace`, base `4 dp`)
`xs = 4` · `sm = 8` · `md = 12` · `lg = 16` · `xl = 20` · `xxl = 24` · `section = 28` · `hero = 40`.

### Rayons imbriqués (`AppRadius`)
- `sm = 10` : petits contrôles internes et indicateurs.
- `md = 14` : champs de saisie, boutons standards, éléments de liste internes (`22 - 8 = 14`).
- `lg = 20` : panneaux de réglages et formulaire principal.
- `xl = 28` : feuilles modales et dialogues.
- `full = 999` : boutons circulaires matériels (`MicKey`, `StudioIconButton`).

### Élévation
Un seul niveau d'élévation : fond plat `background`, panneaux `surface` délimités par une bordure `1 px` (`border`). Aucune ombre colorée ni superposition de cartes dans des cartes.

---

## 5. Composants propriétaires (`lib/widgets/` & `lib/app/atmosphere.dart`)

| Composant | Rôle | États pris en charge |
|---|---|---|
| `BrandMark` | Monogramme acoustique Diapason (trois barres harmoniques dans un arc de précision) | Clair / Sombre |
| `VoiceOrb` | Cœur acoustique radial (36 barres harmoniques + membrane satinée) | Repos (figé), Connexion, Écoute (`micAmplitude`), Réponse ambre (`outputAmplitude`), Erreur |
| `MicKey` | Touche micro tactile `68 dp` / `58 dp` avec anneau de niveau et haptique | Normal, Survol, Focus, Pressé, Connexion (annulable), Actif (Arrêt) |
| `StatusLine` | Indicateur d'état non encadré avec mini-waveform 3 barres | Repos, Connexion, Écoute, Réponse, Erreur (`liveRegion: true`) |
| `StudioButton` | Bouton d'action (`primary`, `secondary`, `tonal`, `danger`, `ghost`) | Normal, Survol, Focus, Pressé, Désactivé, Chargement |
| `StudioIconButton` | Bouton circulaire `>= 48 × 48 dp` | Normal, Survol, Focus, Pressé, Désactivé |
| `StudioSurface` | Conteneur architectural plat avec bordure `1 px` | Clair / Sombre, option `subtle` / `tinted` |
| `HairlineDivider` | Filet `1 px` net aligné sur la grille | Clair / Sombre |
| `TranscriptEntry` | Entrée éditoriale de conversation avec copie en un geste | Utilisateur / Gemini, horodatage tabulaire |
| `TranscriptSheet` | Feuille modale d'historique en direct | État vide soigné, flux temps réel, copie |

---

## 6. Mouvement & budgets de latence (`lib/app/motion.dart`)

- `micro` : `140 ms` (retour d'appui, survol, segment).
- `fast` : `220 ms` (bannières, apparitions de messages, changement de libellé).
- `medium` : `320 ms` (transition scène repos ↔ session active).
- `page` : `360 ms` (fondu + glissement discret `0.04`).
- Courbes : `Cubic(0.2, 0.0, 0.0, 1.0)` (entrée/emphase), `Cubic(0.3, 0.0, 1.0, 1.0)` (sortie).
- Accessibilité : `MediaQuery.disableAnimationsOf(context)` ramène toutes les durées à `Duration.zero` et fige le cœur acoustique.

---

## 7. Accessibilité & performance

- Toutes les cibles tactiles mesurent **`>= 48 × 48 dp`**.
- `Focus` clavier visible via `borderStrong` / `accent` sur les champs et boutons (Web / desktop).
- `liveRegion: true` sur les états de session, bannières d'erreur, reconnexions et retours de clé API.
- `VoiceOrb` n'exécute **aucun `Ticker`** à l'état `disconnected` ou `error` ; les objets `Paint` sont pré-alloués et le tout est isolé dans un `RepaintBoundary`.
- Zéro `BackdropFilter` et zéro `MaskFilter.blur` plein écran pour préserver la marge CPU/GPU de la chaîne audio temps réel (`record` + `flutter_soloud`).
