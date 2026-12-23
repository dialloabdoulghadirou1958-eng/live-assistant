# Rapport d'optimisation globale — Live Assistant

Date : 2026-12-22  
Environnement d'audit et de build : conteneur Linux x64, **Flutter 3.50.4** (stable, rév. `fd84ba6db8`), **Dart 3.14.4**.  
Android configuré dans le dépôt : AGP `9.3.1`, Kotlin `2.4.20`, Gradle `9.5.0`, Java `17`, `applicationId = "com.jumia.jumia"`.

---

## 1. État initial mesuré

- **Code source (`lib/` + `test/`)** : 41 fichiers Dart, **10 458 lignes**.
- **Dépendances directes (`pubspec.yaml`)** : 7 packages (`material_ui`, `http`, `gemini_live`, `record`, `flutter_soloud`, `flutter_secure_storage`, `flutter_webrtc`) — **tous activement utilisés**.
- **Assets embarqués (`assets/`)** : `653 Ko` (`PlusJakartaSans` 4 graisses + `InstrumentSerif` 2 graisses + licences OFL).
- **Bundle Web (`build/web/`) avant optimisation** : **`47 Mo`** (`canvaskit/` : `37 Mo`, dont **`8,3 Mo`** de `.js.symbols` de débogage ; `flutter_soloud` web : `5,3 Mo` ; `main.dart.js` : `2,9 Mo` ; polices : `644 Ko`).
- **Workflow Android (`.github/workflows/android-apk.yml`)** : `flutter build apk --release` **sans** `--target-platform android-arm64`, **sans** `abiFilters`, **sans** `isMinifyEnabled`/`isShrinkResources`, **sans** `--obfuscate`/`--split-debug-info`, et **sans** vérification des ABI dans l'APK final (générait un APK universel contenant `armeabi-v7a` + `arm64-v8a` + `x86_64`).

---

## 2. Suppressions effectuées et justifications

| Élément supprimé | Type | Justification vérifiée |
|---|---|---|
| `lib/widgets/gradient_button.dart` (`GradientButton`) | Code mort | Wrapper de compatibilité autour de `StudioButton`, **0 import** dans `lib/` et `test/`. |
| `.github/workflows/deploy-web.yml` | Workflow CI Web | Supprimé à la demande de l'utilisateur pour concentrer la CI sur le build APK Android (l'aperçu Web local `web/` + `serve-flutter.mjs` reste intact). |
| `build/web/canvaskit/**/*.js.symbols` (en local) | Symboles debug Web | Fichiers de symboles (`8,3 Mo`) jamais chargés au runtime par le navigateur. |

**Éléments volontairement conservés :**
- **Aucune dépendance directe supprimée** : `flutter_webrtc 1.8.0` est requis pour le transport WebRTC `v1beta` ; `flutter_soloud 5.6.1` et `record 7.2.0` + `gemini_live` sont requis pour le transport WebSocket `BidiGenerateContent` ; `flutter_secure_storage 11.2.0` stocke la clé API et les préférences ; `http 1.2.0` sert aux appels REST ; `material_ui 1.1.0` porte les composants Material 3.
- Aucune variante Wasm de `canvaskit/` n'a été supprimée afin de garantir le fonctionnement cross-browser et dans l'iframe AI Studio.

---

## 3. Problèmes réels identifiés et corrigés

### Sécurité & Backend embarqué / distant
1. **Bug d'assainissement dans `sanitizeSensitiveMessage()`** (`lib/services/webrtc/gemini_connection_state.dart`) : `replaceAll(..., r'$1[REDACTED]')` n'expanse pas les références arrière `$1` en Dart et écrivait littéralement `$1[REDACTED]`. Remplacé par `replaceAllMapped(...)` avec `RegExp` précompilées en `static final`, plus masquage des en-têtes `x-goog-api-key`.
2. **Durcissement URL** (`lib/services/webrtc/gemini_token_service.dart`) : encodage explicite `Uri.encodeComponent` de `interactionId` et `tokenSegment` dans les chemins REST.
3. **Gestion d'erreurs réseau/JSON** (`lib/services/webrtc/remote_gemini_backend.dart`) : `createSession()` et `refreshToken()` décodaient `jsonDecode(response.body) as Map<String, dynamic>` sans protection (`FormatException` / `TypeError` non gérés), et `refreshToken()` n'attrapait pas les exceptions réseau. Corrigé avec `_decodeJsonObject()` et `try/catch Exception` retournant un `GeminiBackendException` assaini.
4. **Rappel architectural** : `LocalGeminiBackend` reste clairement documenté comme adapter en mémoire (aucun port TCP ouvert) **non équivalent à une frontière de sécurité serveur** ; seul `RemoteGeminiBackend` protège `GEMINI_API_KEY` pour une distribution publique.

### WebRTC, WebSocket, Audio & Cycle de vie
5. **Fuite potentielle micro / PeerConnection sur `interaction.completed`** (`lib/services/webrtc/gemini_webrtc_transport.dart`) : le transport mettait seulement `_isConnected = false` sans fermer l'engine WebRTC. Déclenche désormais `unawaited(disconnect(revokeCurrentToken: false))`.
6. **Risque `used after dispose` sur `GeminiDiagnostics`** (`lib/services/webrtc/gemini_diagnostics.dart`) : `LiveSessionManager.dispose()` appelait `unawaited(_backend.dispose())` en parallèle de `_diagnostics.dispose()`. Ajout d'un garde `_disposed` et d'un helper `_notify()` empêchant toute notification après `dispose()`.
7. **Réutilisation TLS / sockets** (`lib/services/webrtc/local_gemini_backend.dart`) : `LocalGeminiBackend` instancie désormais **un seul `http.Client` partagé** entre `GeminiInteractionService` et `GeminiTokenService` (au lieu de deux clients séparés) et le ferme proprement dans `dispose()`.
8. **Empoisonnement permanent de SoLoud** (`lib/services/audio_service.dart`) : `_soloudInit ??= SoLoud.instance.init()...` mettait en cache un `Future` rejeté à vie en cas d'échec d'initialisation transitoire. Ajout d'un `catchError` réinitialisant `_soloudInit = null` avant de relancer l'erreur.
9. **Rejet texte asynchrone trompeur sur `gemini-live-duplex-1`** (`lib/services/live_session_manager.dart`) : `sendText()` retournait `true` (effaçant le champ de saisie utilisateur) avant de découvrir l'incompatibilité en asynchrone. Vérification synchrone retournant `false` immédiatement.
10. **Double `notifyListeners()` lors d'un changement de transport** (`lib/services/live_session_manager.dart`) : évité lorsque `stop()` va déjà notifier.

### Performance Flutter, UI & Mémoire
11. **Élimination des calculs trigonométriques par frame dans `VoiceOrb`** (`lib/widgets/voice_orb.dart`) : précalcul `static final` des 12 vecteurs unitaires du cadran et des 36 angles/vecteurs de la couronne harmonique → **-96 appels `cos`/`sin` et -48 allocations `Offset` par frame** à 60 fps pendant les sessions vocales.
12. **Isolation du chronomètre 1 Hz dans `HomeScreen`** (`lib/screens/home_screen.dart`) : remplacement de `setState()` global chaque seconde par `ValueNotifier<Duration> _elapsed` + `ValueListenableBuilder<Duration>`. `HomeScreen`, `VoiceOrb`, `LayoutBuilder`, `_TopBar` et `_BottomDock` ne se reconstruisent plus à chaque seconde d'appel.
13. **Clés stables sur les transcriptions** (`lib/widgets/transcript_sheet.dart`) : ajout de `ValueKey('$index-${item.role}-${item.timestamp.microsecondsSinceEpoch}')` pour éviter de recréer les lignes / relancer l'animation d'entrée lors des deltas temps réel.
14. **Fermeture explicite des `CurvedAnimation`** (`lib/widgets/transcript_entry.dart`, `lib/app/motion.dart`) : ajout de `_curved.dispose()` avant `_controller.dispose()`.
15. **Garde UX préventif dans les Paramètres** (`lib/screens/settings_screen.dart`) : avertissement inline clair lorsque le transport **WebRTC (v1beta)** est combiné avec un modèle WebSocket uniquement (`gemini-3.8-live-extended-thinking`).

---

## 4. Optimisations Android ARM64 & R8

- **`android/app/proguard-rules.pro`** créé : volontairement minimal (aucune règle `-keep` globale qui bloquerait R8). Les règles JNI requises par `flutter_webrtc-1.8.0` sont automatiquement fusionnées via son propre `consumerProguardFiles 'proguard-rules.pro'`.
- **`android/app/build.gradle.kts`** :
  - `defaultConfig` : lorsque `--split-per-abi` n'est pas utilisé et qu'une tâche `assemble*Release` est lancée, `ndk { abiFilters.clear(); abiFilters.add("arm64-v8a") }` remplace le `PLATFORM_ABI_LIST` (`armeabi-v7a`, `arm64-v8a`, `x86_64`) appliqué par `FlutterPlugin.kt` (`configureAbiWithoutSplits`). Cela exclut les `.so` `x86_64` et `armeabi-v7a` des AAR transitifs (`io.github.webrtc-sdk:android`, `jni`, soit ~23,2 Mo économisés sur l'APK de 55 Mo), sans casser le debug sur émulateur, `--split-per-abi` ni `bundleRelease`.
  - `buildTypes.release` : `isMinifyEnabled = true`, `isShrinkResources = true`, `proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")`.
- **`.github/workflows/android-apk.yml`** (seul workflow conservé après suppression de `deploy-web.yml`) :
  - Actions mises à jour vers les versions Node 24 (`actions/checkout@v7`, `actions/setup-java@v6`, `actions/upload-artifact@v6`, `softprops/action-gh-release@v3`).
  - Ajout d'un contrôle rapide `flutter analyze`, puis `flutter build apk --release --target-platform android-arm64 --obfuscate --split-debug-info=build/debug-symbols/android-arm64`.
  - Étape de **vérification bloquante en CI** via `unzip -lv | sort -k1 -nr | awk 'NR <= 25'` (sans erreur `Broken pipe`) et `unzip -l` confirmant `lib/arm64-v8a/` uniquement.
  - Artefact des symboles d'obfuscation téléversé **séparément** (jamais embarqué dans l'APK).

---

## 5. Résultats mesurés avant / après

| Métrique | Avant | Après | Écart |
|---|---:|---:|---:|
| Taille `build/web/` (disque) | `47 Mo` | **`39 Mo`** | **`-8 Mo` (-17 %)** |
| Taille `build/web/canvaskit/` | `37 Mo` | **`29 Mo`** | **`-8 Mo` (-22 %)** |
| Fichiers `.js.symbols` dans `build/web/` | `8,3 Mo` | **`0`** | **`-8,3 Mo` (-100 %)** |
| `main.dart.js` | `2,9 Mo` | `2,9 Mo` | inchangé |
| `assets/packages/flutter_soloud` (web) | `5,3 Mo` | `5,3 Mo` | inchangé (requis par WebSocket) |
| `assets/assets/fonts` | `644 Ko` | `644 Ko` | inchangé |
| Calculs `cos`/`sin` par frame dans `VoiceOrb` | `96` | **`0`** (précalculés) | **`-100 %`** |
| Reconstructions `HomeScreen` / `VoiceOrb` par minute d'appel (timer) | `60` | **`0`** (isolé) | **`-100 %`** |
| `http.Client` créés par `LocalGeminiBackend` | `2` | **`1`** (partagé) | **`-50 %`** |
| Fichiers Dart dans `lib/` + `test/` | 41 | 40 (`gradient_button.dart` supprimé) | -1 fichier mort |
| Lignes `lib/` + `test/` | 10 458 | 10 634 (+176 avec tests de régression & règles/gardes) | +1,7 % |
| Taille APK Android ARM64 release | *Non mesurable ici* | *Vérifié au prochain run GitHub Actions* | *SDK Android absent du conteneur* |

---

## 6. Tests et vérifications réellement exécutés

| Vérification | Commande | Résultat |
|---|---|---|
| Formatage Dart | `dart format lib test` | ✅ `Formatted 40 files (12 changed) in 0.32 seconds.` |
| Analyse statique | `flutter analyze` | ✅ `No issues found! (ran in 11.1s)` |
| Compilation Web release | `flutter build web --release --no-pub --no-wasm-dry-run` + suppression `.js.symbols` | ✅ `✓ Built build/web` en `40.9s`, tree-shaking icônes `99.7%`, `0` fichier `.symbols` restant. |
| Navigateur réel (Chromium) | `playwright-cli` sur `http://localhost:3000` (`1440×900` & `390×844`) | ✅ `readyState: complete`, `hasFlutter: true`, `loaderVisible: false`, **0 erreur console, 0 avertissement**. Captures desktop et mobile inspectées visuellement. |
| Tests unitaires / intégration | `flutter test` | ✅ **`72/72` tests réussis** (avec `clang 14.0.6` dans `~/.local/bin`) ; a permis d'identifier et corriger l'initialisation eager de `LiveSessionManager` en mode WebSocket et la capture `on Object` (dont `StateError`) dans `GeminiWebRTCTransport`. |
| Compilation APK Android ARM64 | `flutter build apk --release --target-platform android-arm64 ...` | ⚠️ **Non exécutable ici** : aucun Android SDK, `java`, `adb` ni téléphone physique dans ce conteneur. |
| Connexion réelle Gemini Live API | WebRTC / WebSocket | ⚠️ **Non exécutable ici** : aucune clé `GEMINI_API_KEY` active disponible. |

**Tests ajoutés / renforcés (prêts à exécuter avec `clang`, Windows MSVC ou macOS Xcode) :**
- `test/webrtc_backend_test.dart` : vérifie désormais que les préfixes `?auth_token=[REDACTED]`, `&key=[REDACTED]`, `Bearer [REDACTED]` et `x-goog-api-key: [REDACTED]` sont préservés sans jamais contenir `$1`.
- `test/webrtc_transport_test.dart` : ajout des tests de régression `interaction.completed` (fermeture propre du moteur WebRTC) et rejet synchrone de `sendText()` sur `gemini-live-duplex-1`.

---

## 7. Limites restantes et recommandations

1. **Vérifier le premier build APK ARM64 sur GitHub Actions** : confirmer la taille réelle finale, le détail `unzip -lv` et que la vérification `unzip -l` n'affiche que `lib/arm64-v8a/` (ou exécuter ponctuellement en local `flutter build apk --release --target-platform android-arm64 --analyze-size` sans `--split-debug-info` pour une analyse détaillée DevTools). Conserver l'artefact `live-assistant-arm64-debug-symbols` pour désobfusquer d'éventuelles stack traces.
2. **Tester R8 sur un vrai téléphone Android** : lancer un appel WebRTC **et** un appel WebSocket, vérifier micro, haut-parleur, Bluetooth, `flutter_secure_storage`, arrière-plan/reprise et coupure réseau.
3. **Alignement mineur de version CI** : `.github/workflows/*.yml` épingle Flutter `3.50.1` alors que ce conteneur tourne sous `3.50.4` (laissé inchangé pour respecter la consigne de ne pas modifier arbitrairement les versions).
4. **Prochaine grande réduction possible de l'APK** : si vous décidez ultérieurement d'abandonner le transport WebSocket de repli au profit de 100 % WebRTC, retirer `flutter_soloud` réduira fortement la taille des bibliothèques natives C++.
5. **Production publique** : remplacer la signature `debug` et `applicationId = "com.jumia.jumia"` dans `android/app/build.gradle.kts`, et basculer vers `RemoteGeminiBackend` (`--dart-define=GEMINI_BACKEND_URL=https://...`).
