# Live Assistant — Instrument UI Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the generic aurora/glass UI with the warm, editorial “Instrument” design system across onboarding, home, and settings, without changing session, audio, or key logic.

**Architecture:** A new token layer (`AppColors` ThemeExtension, `AppText`, `AppTheme`) and flat primitives (`PaperBackground`, `Hairline`, `MonoLabel`) feed three rewritten screens and four rewritten widgets. Bundled IBM Plex fonts replace the system default. All motion is shortened and made non-decorative.

**Tech Stack:** Flutter 3.50.1, `material_ui`, bundled IBM Plex (OFL), existing `gemini_live`/`record`/`flutter_soloud` stack.

**Spec:** `docs/superpowers/specs/2026-12-20-live-assistant-instrument-design.md`

## Global Constraints

- No backend, no model change: `gemini-3.8-live` stays.
- API key only in `flutter_secure_storage`; never logged or hardcoded.
- Preserve public behavior: start/stop, barge-in, background suspend, text send.
- All UI copy stays French.
- No gradients, no `BackdropFilter`, no glow, no decorative shadows.
- Touch targets ≥ 48 dp; text contrast ≥ 4.5:1.
- `flutter test` must run without a real API key.
- Do not run `flutter build apk`.
- This directory is not a git repository: no commit steps.

## Review Focus

- Long French transcripts at 320 px width: must wrap without horizontal overflow and keep the label/time row readable.
- Dark mode: `line` vs `paper` must remain visible; accent text on dark must stay ≥ 4.5:1.
- Reduced motion: mic breath, status pulse, and signal phase must stop; state must remain legible.
- Web font loading: if an asset fails, the app must fall back to the platform font without layout breakage.
- Keyboard/IME on the home input: the dock must not cover the field or the send button.

---

### Task 1: Foundation — fonts, tokens, theme, motion, background

**Files:**
- Create: `assets/fonts/` (7 TTFs + `OFL.txt`)
- Modify: `pubspec.yaml`
- Rewrite: `lib/app/theme.dart`
- Rewrite: `lib/app/motion.dart`
- Create: `lib/app/paper_background.dart`
- Create: `lib/widgets/mono_label.dart`

**Interfaces:**
- Produces: `AppTheme.light()`, `AppTheme.dark()`, `AppColors.of(context)` with fields `paper, surface, ink, inkSoft, line, lineStrong, accent, onAccent, accentSoft, error, micFill, onMic`; `AppText.serif/display/body/mono`; `PaperBackground({child})`; `Hairline({color, indent})`; `MonoLabel(text, {color, size, letterSpacing})`.

- [ ] **Step 1: Download the 7 static IBM Plex TTFs and the OFL license into `assets/fonts/`.**
- [ ] **Step 2: Declare the three families with weights 400/500/600 in `pubspec.yaml`; run `flutter pub get`.**
- [ ] **Step 3: Rewrite `theme.dart` with the light/dark token tables from the spec, a matching `ColorScheme`, flat component themes (radius 8/12, no elevation, underline inputs), and `AppText`.**
- [ ] **Step 4: Rewrite `motion.dart` with 160/240/400/320 ms tokens, `easeOutCubic`, fade+12 px page transition, 45 ms stagger.**
- [ ] **Step 5: Add `PaperBackground` (paper fill + deterministic 2–3 % grain, `RepaintBoundary`) and `Hairline`.**
- [ ] **Step 6: Run `flutter analyze`; expect no issues in the new files.**

### Task 2: Home — header, status, transcript, signal, input, mic key

**Files:**
- Rewrite: `lib/screens/home_screen.dart`
- Rewrite: `lib/widgets/status_pill.dart` → `StatusLine`
- Rewrite: `lib/widgets/transcript_bubble.dart` → `TranscriptEntry`
- Rewrite: `lib/widgets/live_waveform.dart` → `SignalTrace`
- Rewrite: `lib/widgets/aurora_mic_button.dart` → `MicKey`
- Modify: `test/widgets_test.dart`

**Interfaces:**
- Consumes: Task 1 tokens/primitives.
- Produces: `StatusLine(state)`, `TranscriptEntry(item)`, `SignalTrace(micAmplitude, outputAmplitude, height)`, `MicKey(onToggle, isActive, isConnecting, amplitude)`.

- [ ] **Step 1: Implement `StatusLine` as a flat mono row (dot + label), keeping all five state labels.**
- [ ] **Step 2: Implement `TranscriptEntry` as label/time + sans text + bottom hairline; keep `Vous`/`Gemini` labels and `SelectableText`.**
- [ ] **Step 3: Implement `SignalTrace` as two 1.5 px polylines on a 1 px baseline, no fill/glow; idle flat line; real amplitude history.**
- [ ] **Step 4: Implement `MicKey` as a 104 px matte circle + 1 px offset ring; amplitude scales the ring; active fill accent; no ripple/rotation.**
- [ ] **Step 5: Rewrite `home_screen.dart`: 64 px header, status row, editorial transcript/empty state, signal strip, flat input, mic dock, flat error banner.**
- [ ] **Step 6: Update `test/widgets_test.dart` imports/types for `StatusLine` and `TranscriptEntry`; keep content assertions.**
- [ ] **Step 7: Run `flutter analyze` and the widget tests in the temp copy.**

### Task 3: Onboarding — editorial split + flat form

**Files:**
- Rewrite: `lib/screens/api_key_setup_screen.dart`
- Modify: `test/widgets_test.dart` if a finder changes.

**Interfaces:**
- Consumes: Task 1 tokens/primitives.
- Produces: same `ApiKeySetupScreen(settings)` behavior; `Commencer` label and visibility icon preserved.

- [ ] **Step 1: Implement responsive split (≥ 720 px two columns, otherwise stacked) with serif hero and mono metadata.**
- [ ] **Step 2: Implement underline key field, security note, error text, flat `Commencer` button, key link.**
- [ ] **Step 3: Run `flutter analyze` and the onboarding widget tests in the temp copy.**

### Task 4: Settings — numbered editorial sections

**Files:**
- Rewrite: `lib/screens/settings_screen.dart`

**Interfaces:**
- Consumes: Task 1 tokens/primitives.
- Produces: same `SettingsScreen(settings)` behavior: key test/save/delete, voice/language sheets, instruction save, theme switch.

- [ ] **Step 1: Implement numbered section headers and flat 56 px rows with hairlines.**
- [ ] **Step 2: Restyle key form, voice/language sheets, model row, instruction field, theme segments, about text.**
- [ ] **Step 3: Run `flutter analyze`.**

### Task 5: Cleanup and verification

**Files:**
- Delete: `lib/app/aurora_background.dart` (superseded by `paper_background.dart`)
- Delete: old widget files if renamed.
- Modify: `README.md` (design section), `web/index.html` (theme-color meta).

- [ ] **Step 1: Remove superseded files and grep for `Aurora`, `GlassPanel`, `aurora_`, `glass`; expect no UI references.**
- [ ] **Step 2: `dart format lib test`; `flutter analyze`; expect “No issues found”.**
- [ ] **Step 3: Sync `lib/`, `test/`, `pubspec.yaml` to the temp copy (keeping its audio stub and soloud removal); run the full suite; expect 33/33.**
- [ ] **Step 4: Run `flutter run -d chrome --web-port=5599`; verify HTTP 200, title, font assets, no overflow in the console.**
- [ ] **Step 5: Report compiled/tested/device-verified status honestly.**
