# Kamfall v0.1 — Engineering Checklist

Working branch: `feat/kamfall-v0.1` (never pushed without explicit approval).

## Phase 1 — Repository Audit & Baseline

### Architecture (request lifecycle)

- **User input:** `FreefallApp` (`app/Sources/FreefallApp`) captures typed/voice input, holds the main window, menu-bar extra, Settings, onboarding, history and the on-screen companion.
- **Session:** `FreefallClient.ClientSession` opens a WebSocket to the Python brain (`ws://127.0.0.1:8765/v1/session`), sends frames, audio, state and task requests; `Executor` executes `computer.input.*` commands through Accessibility (Background) or CGEvent (Drive).
- **Brain:** `src/freefall/cli.py serve` → `server/session.py` `Session` → `Brain` (`brain/loop.py`). `Session.start` activates a task and `Session.plan` runs `Brain.run` under the acting lock (`safety/acting.py`).
- **Prompt/context:** `brain/prompt.py` builds the system prompt and per-turn context (frames, element table, feedback, memory, notes).
- **Streaming/parsing:** providers (`src/freefall/providers/*`) yield deltas → `brain/stream_guard.py` deduplicates/reorders/snapshot-normalizes → `commands.LineParser` emits complete lines → dispatcher queue → `SafetyGate` → `WireSink` → `SessionBrain._dispatch`.
- **Execution/feedback:** Wire commands go to `ClientSession` → `Executor` → `InputTap`/CGEvent; `FrameGate`/`ScreenCapturer` pushes frames back with monotonic seq; `Brain._settle`/`app_response_timeout_s` waits for a fresh changed frame (seq/tracked state).
- **Completion:** `done` line → `_verify_done` (`step_done` decider) → `RunResult` status (`done|asked|max_turns|timeout|stopped|stuck|unverified|error`).
- **Providers:** `config.py` resolves `vendor:model` and env-key names; keys are passed by the app only to its own brain child (`BrainProcess`, Keychain `ai.kamfall.app`, migrated from `ai.freefall.app`). No plaintext secrets in files/logs.
- **Speech:** cloud STT via `audio/stt.py`; on-device `audio/local_speech.py` (ONNX Runtime via `onnx-asr`, models under `~/Library/Application Support/Kamfall/models` with legacy reuse, SHA-256 checked, resumable partials); app UI `SpeechModel.swift`/`SpeechInstall.swift`.
- **Build:** `scripts/install.sh` (brain venv), `app/scripts/bundle.sh` (SwiftPM release + `Kamfall.app` bundle + codesign), `app/scripts/local-identity.sh` (stable local signing identity `Kamfall Local Signing`).

### Reusable abstractions

- `StreamGuard`, `SafetyGate`, `acting()` lock, `KillSwitch`, `InputTap` takeover, repeat guard in `Brain._after_repeat`.
- `Executor` AX verification (`waitForAXValue`, `didAXInsert`) extended with `TypingGuard` duplicate suppression.
- `KeychainStore`, `BrainLaunch`, `BrainProcess` for keys/child lifecycle/process-group termination.
- `LocalSpeech` catalog + `SpeechInstall` state machine for model management.

### Baseline (before changes)

- Python: baseline pytest reached 42% before the tool session window; no existing test failures observed in that partial run. Final full suite after all phases: **7165 passed, 46 skipped, 0 failed** (`EXIT:0`, `.scratch/pytest-full2.log`).
- Swift: `swift build --package-path app` succeeded with warnings fixed in Phase 8 (final tests: **728 passed**: 322 FreefallApp, 299 FreefallCore/Client, 107 Client; zero Swift compiler warnings):
  - `FreefallCore/Draw.swift:343` — `where n == 4` bound only the last pattern (out-of-bounds risk).
  - `FreefallClient/Capture.swift:184,452` — non-Sendable captures (`ScreenCapturer`, `SCContentFilter`).
  - `FreefallClient/UI/BuddyModel.swift:320` — non-Sendable `self` capture.
  - `FreefallClient/UI/DrawLayer.swift:211` — deprecated `onChange(of:perform:)`.
  - `FreefallApp/main.swift:261` — non-Sendable `NSScreen` capture.
  - `FreefallApp/SpeechModel.swift:108` — weak capture mismatch.
  - `FixtureApp/main.swift:273` — deprecated `NSColor.current`.
  - Linker notices: CLT toolchain injects `/Library/Developer/CommandLineTools/Developer/...` search paths (not present on CLT-only Macs).

### Phase gates

- [x] Phase 1 Baseline recorded
- [x] Phase 2 Duplicate typing / repeated actions / unsafe execution (commit a228a49)
- [x] Phase 3 Planner reliability, performance & diagnostics (commit cbbacfe)
- [x] Phase 4 Native & generic OpenCode integration (commit cbbacfe)
- [x] Phase 5 Standalone macOS app, main window & kill-switch safety (commit d4b6ef0)
- [x] Phase 6 Local NVIDIA Parakeet TDT 0.6B v3 speech recognition (commit d4b6ef0)
- [x] Phase 7 Rebrand to Kamfall & sky-blue visual identity (commit d4b6ef0)
- [x] Phase 8 UI layout audit, settings redesign & warning fixes (commit d4b6ef0)
- [x] Phase 9 Release build, signing, final verification & deliverables
  - Release bundle: `app/build/Kamfall.app` (`ai.kamfall.app`, version 0.1.0), signed with stable local
    identity `Kamfall Local Signing`, `codesign --verify --deep --strict` valid on disk, `plutil -lint` OK,
    `LSUIElement=false`.
  - App smoke: `--shot popover` rendered and exited 0; `--self-test` launched the bundled brain with the
    Demo model, completed onboarding demo dry-run (`ok: true`, 5 planned steps, 0 posted).
  - Python full suite: 7165 passed, 46 skipped, 0 failed. Swift full suite: 728 passed, 0 failed.
  - Swift target warnings: 0. Only Apple CLT-toolchain `ld` search-path notices remain for the
    non-existent `/Library/Developer/CommandLineTools/Developer/Library/Frameworks` path injected by
    SwiftPM on CLT-only Macs (documented in README).
  - Manual/credentialed QA remaining: live OpenCode Go / Zen / custom endpoint credentials, live
    Parakeet v3 670 MB download + microphone transcription, real multi-display/Rectina GUI actions,
    Cmd+Tab/Dock/Cmd+Q visual interaction with a live task, emergency-stop mid-task.
