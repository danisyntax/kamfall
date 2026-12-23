# Changelog

## Kamfall v0.1.0 — 2026-12-23

First standalone Kamfall release, forked from Freefall 0.3.0 (MIT).

### Automation & safety
- Added at-most-once action ledger with `action_id` scoped to `(task_id, turn, index)` and structured action outcomes.
- Added cumulative snapshot detection to `StreamGuard` alongside replay/reorder/restart protection.
- Added verified text entry (`TypingGuard`): skips typing when the confirmed target field already holds the intended text; AX `AXValue` verification with duplicate suppression; legitimate repeats/new fields still work.
- Configurable no-progress circuit breaker, bounded transient retries with exponential backoff, model response timeout, and cancellation integrity.
- Structured local telemetry fields (task, turn, provider, model latency, action id/duration, screenshot sequence, retry reason, duplicate prevention, cancellation, terminal status) with bounded log retention (last 20 session logs).
- Main-window Stop / Esc Esc / optional global shortcut / window-close stop; `Cmd+Q` terminates the brain process group (verified process-group `setsid` + group kill).

### Planner & diagnostics
- Settings → Advanced: max turns (default 20), model response timeout (120 s), connection timeout (15 s), transient retries (2), no-progress attempts (2), max output tokens, streaming toggle.
- Diagnostics actions: View Logs, Export Sanitised Diagnostics, Clear Logs, Test Provider Connection, Check Permissions, Restart Brain.
- Distinct HTTP 401 / 403 / 429 / 5xx messages.

### OpenCode & providers
- Native OpenCode provider (`opencode`, `opencode-go`, `opencode-zen`, `opencode-compatible`) using official documented endpoints, Bearer auth, `x-opencode-session`, identifying User-Agent, reasoning-content separation, capability verification from the model list, reasoning effort validation, and per-provider base URL/timeout/max output tokens/streaming/custom headers.
- Models settings UI: provider selector, model picker + free-text model ID, Refresh Models, API key input with visibility toggle (Keychain), real Test Connection, reasoning effort picker, Vision/Streaming/Reasoning indicators, clear auth/connection error states.
- Remote providers stay remote behind localhost proxies; non-default Ollama/LM Studio/vLLM loopback ports are not treated as local.

### macOS app
- Regular Dock app with visible menu bar, `Cmd+Tab`, Dock reopen, standard `Cmd+Q`/`Cmd+W`/`Cmd+,`, optional menu-bar extra.
- New dedicated main window: command input, voice button, Start/Pause/Resume/Stop, live status chips (observing screen, listening, controlling computer), provider/model summary, mode selector, live task timeline, recent tasks, Settings, connection/permission indicators.
- Closing the main window stops automation by default (explicit opt-in background mode with persistent indicator).

### Rebrand & visual identity
- Renamed user-facing branding to Kamfall; new `app/Resources/Kamfall-Info.plist` (`ai.kamfall.app`), `app/build/Kamfall.app`, sky-blue icon, Dock/menu/window titles, permission strings, docs.
- Sky-blue theme tokens: `#38BDF8`, `#0EA5E9`, `#7DD3FC`, `#0284C7`, `#111827`, light/dark support, conventional warning/error/stop colours preserved.
- Non-destructive migration for Freefall settings, Keychain credentials, config file and speech model cache.

### Speech
- Parakeet TDT 0.6B v3 (`parakeet:v3`) retained as first-class offline model; runtime documented (ONNX Runtime CPU via `onnx-asr`).
- Resumable downloads (HTTP Range for dead-process partials), SHA-256 verification, byte/speed/ETA stats, pause/resume/cancel, automatic recovery, storage usage display and clean deletion.

### UI & build
- Settings reorganised into General · Voice · Models · Automation · Safety · Shortcuts · Privacy · Advanced · About; resizable layout, adaptive widths, notification-style refresh; main window resizable.
- Fixed Swift warnings: `Draw.swift` rectangle `where` binding/out-of-bounds guard, `Capture.swift` non-Sendable captures, `BuddyModel` concurrency capture, `DrawLayer` deprecated `onChange`, `main.swift` `NSScreen` capture, `SpeechModel` weak capture, FixtureApp deprecated `NSAppearance.current`, and CLT linker search-path noise.
- Known limitations: live credentialed OpenCode/other provider calls, the 670 MB speech model download, microphone hardware transcription, and code-signed GUI permission flows require manual QA on a Mac with credentials/network/permissions.
