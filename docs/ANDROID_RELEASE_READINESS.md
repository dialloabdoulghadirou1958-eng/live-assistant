# Préparation à la publication Android — Live Assistant

**Date** : 26 décembre 2026  
**Statut** : **NON TESTABLE** pour la compilation APK/AAB et le test sur téléphone réel dans ce conteneur. Code prêt pour compilation reproductible sur poste développeur / CI.

---

## 1. Disponibilité réelle des outils dans ce conteneur

| Outil | État | Détail |
|---|---|---|
| Flutter / Dart | **Présent** | Flutter `3.50.4` (`stable`), Dart `3.14.4` (`/home/appuser/flutter/bin/flutter`) |
| `gcc` | Présent | `/usr/bin/gcc` |
| `clang` | **Absent** | Bloque `flutter test` (`flutter_soloud-5.6.1/hook/build.dart:412:5`) |
| `java` / `javac` / `gradle` | **Absents** | Requis pour `build.gradle.kts` (`JavaVersion.VERSION_17`) |
| Android SDK / NDK | **Absents** | Aucun `ANDROID_HOME` ni `cmdline-tools` |
| `adb` / téléphone physique | **Absents** | `flutter devices` ne détecte que `Linux (desktop)` |
| `sudo` | **Absent** | `uid=1000(appuser)` sans privilèges d'installation système |

**Pourquoi la compilation Android n'a pas été forcée ici** : l'installation d'OpenJDK 17 + Android cmdline-tools + SDK + NDK + cache Gradle représente plusieurs gigaoctets et dépasse souvent `2,8 Go` de RAM libre (`5,0 Go` total sans swap) dans ce conteneur gVisor.

---

## 2. Résultats réels des vérifications exécutées

- `flutter analyze --no-pub` → **RÉUSSI** (`No issues found! (ran in 16.7s)`).
- `flutter build web --release --no-pub --no-wasm-dry-run` → **RÉUSSI** (`✓ Built build/web` en `47.7s`).
- `flutter test --no-pub test/bandwidth_meter_test.dart test/user_settings_test.dart test/network_optimization_test.dart` → **BLOQUÉ** (`Running 'which clang'. Building native assets failed.`).
- `flutter build apk --release` / `flutter build appbundle --release` → **NON TESTABLE** (absence de JDK 17 / Android SDK / Gradle).

---

## 3. Configuration Android auditée (`android/app/build.gradle.kts`)

Points **importants** repérés dans la configuration réelle :

1. **Signature de release** (ligne 54) : `signingConfig = signingConfigs.getByName("debug")` (`TODO` présent). **Indispensable de configurer un keystore release privé** avant toute publication Play Store.
2. **Identifiant d'application** (ligne 19) : `applicationId = "com.jumia.jumia"`. À remplacer par votre identifiant définitif avant première publication.
3. **Filtrage ABI pour APK non-split** (lignes 31-48) : les builds `assemble*Release` sans `--split-per-abi` restreignent `abiFilters` à `arm64-v8a` uniquement (les builds `debug`, `--split-per-abi` et `AAB` conservent les architectures multi-ABI). Utiliser `--split-per-abi` ou `appbundle` pour couvrir `armeabi-v7a` et `arm64-v8a`.
4. **R8 / ShrinkResources** (lignes 58-59) : activés (`isMinifyEnabled = true`, `isShrinkResources = true`).
5. **Diagnostic natif `TrafficStats.UID`** (`MainActivity.kt`) : canal `live_assistant/network_stats` ajouté et connecté au panneau développeur (`PlatformNetworkStats.readUidCounters()`). **Non compilé en Kotlin ici** — à valider au premier build Android.

---

## 4. Commandes reproductibles sur poste développeur / CI Android

Prérequis : JDK 17, Android SDK/NDK, `clang` (pour `flutter test` Linux), `adb`.

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --split-per-abi --dart-define=LIVEKIT_TOKEN_ENDPOINT=https://VOTRE_SERVEUR_PUBLIC/api/livekit/token
flutter build appbundle --release --dart-define=LIVEKIT_TOKEN_ENDPOINT=https://VOTRE_SERVEUR_PUBLIC/api/livekit/token
```

*(Ne jamais passer de clé API Google ou de `LIVEKIT_API_SECRET` via `--dart-define`.)*
