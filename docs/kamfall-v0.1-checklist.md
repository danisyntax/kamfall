# Kamfall v0.1 — Engineering Checklist

Working branch: `feat/kamfall-v0.1` (never pushed without explicit approval).

## Phase 1 — Repository Audit & Baseline

### Architecture (request lifecycle)

- **User input:** `FreefallApp` (`app/Sources/FreefallApp`) captures typed/voice input, holds the menu-bar popover, Settings, onboarding, history and the on-screen companion.
- **Session:** `FreefallClient.ClientSession` opens a WebSocket to the Python brain (`ws://127.0.0.1:8765/v1/session`), sends frames, audio, state and task requests; `Executor` executes `computer.input.*` commands through Accessibility (Background) or CGEvent (Drive).
- **Brain:** `src/freefall/cli.py serve` → `server/session.py` `Session` → `Brain` (`brain/loop.py`). `Session.start` activates a task and `Session.plan` runs `Brain.run` under the acting lock (`safety/acting.py`).
- **Prompt/context:** `brain/prompt.py` builds the system prompt and per-turn context (frames, element table, feedback, memory, notes).
- **Streaming/parsing:** providers (`src/freefall/providers/*`) yield deltas → `brain/stream_guard.py` deduplicates/reorders → `commands.LineParser` emits complete lines → dispatcher queue → `SafetyGate` → `WireSink` → `SessionBrain._dispatch`.
- **Execution/feedback:** Wire commands go to `ClientSession` → `Executor` → `InputTap`/CGEvent; `FrameGate`/`ScreenCapturer` pushes frames back with monotonic seq; `Brain._settle`/`app_response_timeout_s` waits for screen change.
- **Completion:** `done` line → `_verify_done` (`step_done` decider) → `RunResult` status (`done|asked|max_turns|timeout|stopped|stuck|unverified|error`).
- **Providers:** `config.py` resolves `vendor:model` and env-key names; keys are passed by the app only to its own brain child (`BrainProcess`, Keychain `ai.freefall.app`). No plaintext secrets in files/logs.
- **Speech:** cloud STT via `audio/stt.py`; on-device `audio/local_speech.py` (ONNX Runtime via `onnx-asr`, models downloaded to `~/Library/Application Support/Freefall/models`, SHA-256 checked); app UI `SpeechModel.swift`/`SpeechInstall.swift`.
- **Build:** `scripts/install.sh` (brain venv), `app/scripts/bundle.sh` (SwiftPM release + bundle + codesign), `app/scripts/local-identity.sh` (stable local signing identity).

### Reusable abstractions

- `StreamGuard` (stream repeats/reorder/restart) — already covered by `tests/test_stream_repeats.py`.
- `SafetyGate`, `acting()` lock, `KillSwitch`, `InputTap` user takeover, `repeat` guard in `Brain._after_repeat`.
- `Executor` AX type verification (`waitForAXValue`, `didAXInsert`) and `selectedAll` replace-selection.
- `KeychainStore`, `BrainLaunch`, `BrainProcess` for keys/child lifecycle.
- `LocalSpeech` catalog + `SpeechInstall` state machine for model manager.

### Baseline (before changes)

- Python: `pytest` run recorded below (see Baseline run log).
- Swift: `swift build --package-path app` succeeded with warnings:
  - `FreefallCore/Draw.swift:343` — `where n == 4` binds only the last pattern (out-of-bounds risk).
  - `FreefallClient/Capture.swift:184,452` — non-Sendable captures (`ScreenCapturer`, `SCContentFilter`).
  - `FreefallClient/UI/BuddyModel.swift:320` — non-Sendable `self` capture.
  - `FreefallClient/UI/DrawLayer.swift:211` — deprecated `onChange(of:perform:)`.
  - `FreefallApp/main.swift:261` — non-Sendable `NSScreen` capture.
  - `FreefallApp/SpeechModel.swift:108` — weak capture mismatch.
  - `FixtureApp/main.swift:273` — deprecated `NSColor.current` drawing appearance API.
  - Linker warnings: invalid search paths `/Library/Developer/CommandLineTools/Developer/Library/Frameworks` and `.../usr/lib` from `Package.swift`.

### Phase gates

- [ ] Phase 1 Baseline recorded
- [ ] Phase 2 Duplicate typing / repeated actions / unsafe execution
- [ ] Phase 3 Planner reliability, performance & diagnostics
- [ ] Phase 4 Native & generic OpenCode integration
- [ ] Phase 5 Standalone macOS app, main window & kill-switch safety
- [ ] Phase 6 Local NVIDIA Parakeet TDT 0.6B v3 speech recognition
- [ ] Phase 7 Rebrand to Kamfall & sky-blue visual identity
- [ ] Phase 8 UI layout audit, settings redesign & warning fixes
- [ ] Phase 9 Release build, signing, final verification & deliverables
