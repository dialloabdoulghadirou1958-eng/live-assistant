# Live Assistant Hardening Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the defects found by auditing the existing Live Assistant implementation so the direct-to-Gemini voice loop (model `gemini-3.8-live`) is correct, testable on this machine, and runnable on Chrome.

**Architecture:** Keep the existing structure (`GeminiLiveSessionController` from `gemini_live` + app-owned audio pipeline). Introduce a pure-Dart `LiveAudioService` abstraction so tests never import `flutter_soloud` (whose native hook needs MSVC on the Windows host and currently breaks `flutter test`). Harden `LiveSessionManager` around the package controller: single listener, edge-triggered barge-in flush, serialized playback queue with epochs, API-key-change rebuild, background suspend.

**Tech Stack:** Flutter 3.50.1 / Dart 3.14.0, `gemini_live` 2026.12.2, `record` 7.2.0, `flutter_soloud` 5.5.2, `flutter_secure_storage` 11.2.0, `http` (key validation).

**Spec:** User mission dated 2026-12-20 (direct Gemini Live, no personal backend, model `gemini-3.8-live`, secure key storage, barge-in, transcriptions, Android permissions, robustness, tests). User correction during execution: never build an APK; launch on Chrome instead.

## Global Constraints

- No personal backend of any kind; the phone talks directly to Google Gemini Live over WSS.
- Model stays `gemini-3.8-live` (confirmed in official capabilities docs and in the package's `LiveModels.gemini38Live`); never silently substitute another model.
- API key only in `flutter_secure_storage`; never logged, never in source, never in `shared_preferences`.
- No fake/demo functionality; simulations only inside tests.
- No `flutter build apk` (explicit user correction); validate with `flutter run -d chrome`.
- Do not modify Gradle/Kotlin/JDK/Android SDK/minSdk; AndroidManifest keeps only `INTERNET` + `RECORD_AUDIO` if already present.

## Review Focus

- API key changed in Settings while a stale client exists → old key must be dropped and session torn down, never silently reused.
- Barge-in mid-utterance → queued model audio must be flushed once (edge), stale chunks delivered after the flush must not be played.
- App backgrounded mid-conversation → microphone/session must stop cleanly instead of leaking a live mic stream.
- Mic chunk rate (~10-50/s) must not rebuild the whole home screen per chunk.
- `flutter test` on a machine without MSVC must pass (no soloud native hook in the test import graph).

---

### Task 1: Audio abstraction decoupled from flutter_soloud

**Files:**
- Create: `lib/services/live_audio_service.dart` (abstract `LiveAudioService` + top-level `pcmAmplitude(Uint8List)`)
- Modify: `lib/services/audio_service.dart` (`AudioService implements LiveAudioService`, serialized/epoch-guarded playback queue, recorder stop on `stopMic`)
- Modify: `lib/services/live_session_manager.dart` (depend on `LiveAudioService`)
- Modify: `lib/main.dart` (construct `AudioService` as before)
- Create: `test/fakes/fake_live_audio_service.dart`
- Modify: `test/live_session_manager_test.dart` (use fake; `pcmAmplitude` tests move to the pure function)

**Interfaces:**
- Consumes: `record` 7.2.0 `AudioRecorder.startStream(RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1, echoCancel: true, noiseSuppress: true))`; `flutter_soloud` buffer stream at 24000 Hz mono s16le.
- Produces: `LiveAudioService { ValueListenable<double> micAmplitude/outputAmplitude; Future<bool> ensureMicPermission(); Future<String?> startMic(void Function(Uint8List)); Future<void> stopMic(); Future<void> playPcmChunk(Uint8List); Future<void> flushPlayback(); Future<void> stopPlayback(); Future<void> dispose(); }`, `double pcmAmplitude(Uint8List pcm)` (true RMS, silence → 0, full-scale → ~1).

- [ ] **Step 1: Write the failing amplitude test** (quiet buffer ~0.12 must be `< 0.25`; loud buffer `> 0.9`; silence `0`)
- [ ] **Step 2: Run it** — expected to fail against the current offset-biased implementation (and currently blocked entirely by the soloud hook)
- [ ] **Step 3: Implement the abstraction + fake + fixed RMS**
- [ ] **Step 4: Run `flutter test test/live_session_manager_test.dart`** — expected PASS with no soloud hook error

### Task 2: Material imports verified against Flutter 3.50, prune truly unused deps

**Finding (verified by `flutter analyze`):** in Flutter 3.50.1,
`package:flutter/material.dart` is deprecated in favor of
`package:material_ui/material_ui.dart` (Material widgets moved out of the
`flutter` package after v3.47). The existing codebase already imports
`material_ui` correctly — keep it. Only `cupertino_icons` and
`shared_preferences` are unreferenced and get pruned.

**Files:**
- Modify: `pubspec.yaml` (remove `cupertino_icons`, `shared_preferences`; keep `material_ui`)

**Interfaces:**
- Consumes: `material_ui` 1.13+ (official Material location in this SDK).
- Produces: no phantom dependencies; `flutter/material.dart` nowhere.

- [ ] **Step 1: Grep** for `cupertino_icons`, `shared_preferences` usages (none)
- [ ] **Step 2: Prune pubspec, `flutter pub get`**
- [ ] **Step 3: `flutter analyze`** — expected no issues (a trial swap to
  `flutter/material.dart` was reverted: it produces 13 deprecation infos)

### Task 3: LiveSessionManager hardening

**Files:**
- Modify: `lib/services/live_session_manager.dart`
- Create: `lib/services/live_connect_config.dart` (`buildLiveConnectParameters(UserSettings, LiveCallbacks)` — pure, testable)
- Modify: `lib/screens/home_screen.dart` (WidgetsBindingObserver → `manager.suspendForBackground()` on `paused`)
- Modify: `lib/services/user_settings.dart` (`GeminiKeyValidator` sends `x-goog-api-key` header, catches all `Exception`s)

**Interfaces:**
- Consumes: package `LiveConnectParameters`, `GenerationConfig(responseModalities: [Modality.AUDIO], speechConfig: ...)`, `SpeechConfig` built manually (single `voice_config.prebuilt_voice_config.voice_name`, never `SpeechConfig.fromVoice` which serializes conflicting oneof fields), `speechConfig.languageCode = settings.language` (officially supported on `gemini-3.8-live`), empty `AudioTranscriptionConfig()` for input and output (matches official docs; avoid non-standard `language_codes` on a model whose docs only show `{}`/`custom_vocabulary`), controller `handleServerMessageForTesting` for tests.
- Produces: `LiveSessionManager` with `clientApiKey` getter, `suspendForBackground()`, controller listener attached exactly once per client (in `_rebuildClient`), edge-triggered flush + drop-audio-while-interrupted, UI-notify signature guard, `clearHistory()` on manual `start()`, key-change teardown+rebuild.

- [ ] **Step 1: Write failing tests** — speech config JSON has `voice_name` and no `voice` keys; `language_code` present; key change rebuilds client (`clientApiKey` follows settings, deletion → null + fake stop calls); barge-in edge flushes fake exactly once per interruption; `suspendForBackground()` stops fake mic/playback and ends `disconnected`.
- [ ] **Step 2: Run tests** — expected FAIL on current code
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run tests** — expected PASS

### Task 4: Full validation on Chrome (no APK)

**Files:**
- Modify: `README.md` (run instructions, architecture, limits)

- [ ] **Step 1:** `dart format .`
- [ ] **Step 2:** `flutter analyze` — expected no issues
- [ ] **Step 3:** `flutter test` — expected all pass
- [ ] **Step 4:** `flutter run -d chrome` — expected app compiles, serves, and shows first-run API-key screen (or home if a key is stored in that browser profile); capture the reported URL/port. Never run `flutter build apk`.

## Self-Review

- Spec coverage: key lifecycle (Tasks 1/3 + existing settings UI/tests), live session + barge-in + transcriptions (Task 3), audio formats (Task 1), robustness/background (Task 3), tests (Tasks 1/3), validation commands (Task 4, APK replaced by Chrome per user correction).
- Type consistency: `LiveAudioService`/`pcmAmplitude`/`buildLiveConnectParameters`/`suspendForBackground` defined once in Task 1/3 interfaces and used verbatim later.
- Gaps: real microphone/speaker behaviour and live model acceptance cannot be proven without a physical Android device and a real API key; Task 4 proves compilation + first screen on Chrome only, stated as such in the final report.
