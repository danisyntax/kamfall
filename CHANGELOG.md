# Changelog

## Kamfall v0.1.1-pre.1 — 2026-12-23

- Fresh focus query (`focus.query` / `focus.result`) with 300 ms budget before focus-dependent lines; stale focus no longer causes false "focused element is unknown" confirmations. Secure/unreadable focus still asks.
- First-token timeout (12 s) and empty-reply retry; watchdog "Still working… model is slow" hint at 8 s and clear stop at 20 s.
- Confirmation wait matches the app pill setting plus 2 s grace, capped at 15 s.
- Paused label auto-resets after 2.5 s. Task outcomes (done, stuck, error, max_turns, timeout) show an under-pointer outcome line.
- Vision policy `auto|always|off`; screenshot triggers for new apps, canvas apps, visual words, no-op streaks and periodic re-grounding; drawing prompt sections omitted for non-drawing tasks.
- On-device Apple Vision OCR for canvas apps (up to 40 regions, 800 ms throttle).
- Push-to-talk captions: `input.heard` (final + interim local partials), caption stack under the pointer, preload of local speech model on session create.
- Compound recipe `open <app> and search for <text>` and local Spotlight `find` for allowlisted documents; `open` opens allowlisted files under home only.
- AX element ordering puts search/text fields first while keeping open menus/popovers on top.
- macOS-only pre-release workflow (`prerelease-mac.yml`), version 0.1.1, release tooling names fixed.

## Kamfall v0.1.0 — 2026-12-23

First standalone Kamfall release, forked from Freefall 0.3.0 (MIT).

### Runtime & responsiveness patch (2026-12-23)
- **Jev-style AX-first mode:** Added `ax_first` (on by default in `Config`, toggleable in **Settings → Automation** and via `--no-ax-first`). Enabled `ax.elements` reporting in whole-screen Drive mode (previously restricted to app-targeted sessions only). When an app exposes an actionable accessibility table (Safari, Finder, Mail, Notes, Music, etc.), Kamfall skips uploading the screenshot JPEG and works directly from the numbered `#N` element list; custom/canvas apps (e.g. FL Studio), Guide mode, retries/repeats, and explicit `look` / `inspect` requests automatically attach the full screenshot. Added a guard that blocks guessed raw `X Y` coordinates during AX-only turns and requests a screenshot instead, tighter prompt guidance to avoid blind `wait 2500/3000` pauses, and safe stderr turn diagnostics (`AX-only` vs image KB) in `brain.log`.
- **App resolution:** Added `OpenTarget.appAliases` (`"Apple Music"` → `Music.app`, `"chrome"` → `Google Chrome.app`, `"vs code"` / `"vscode"` → `Visual Studio Code.app`, `"settings"` / `"system preferences"` → `System Settings.app`, `"files"` → `Finder.app`, `"browser"` → `Safari.app`, `"notepad"` → `TextEdit.app`) plus unambiguous versioned-name prefix matching (e.g. `"FL Studio"` → `FL Studio 20.app`).
- **Instant local commands (OpenSky-inspired):** Added `switch to / go to / bring up / focus <app>` (guarded against tab/page/UI targets and URLs), `open up <app>`, `hey kamfall` / `kamfall` prefixes, `reopen closed tab` (`cmd+shift+t`), `address bar` (`cmd+l`), `reset zoom` (`cmd+0`), `scroll to top` (`cmd+up`), and `scroll to bottom` (`cmd+down`), plus instant `close` / `quit "<frontmost app>"` (`cmd+q`).
- **OpenCode latency:** Reused the pooled keep-alive `httpx.AsyncClient` in `opencode.fetch_models()` and added `OpenCodeProvider.warm()` + `WARM_VENDORS` registration for `opencode`, `opencode-go`, `opencode-zen`, and `opencode-compatible` so TLS and model catalogs warm up before turn 1.
- **Focus handoff & open timing:** Kamfall steps its own windows aside before sending a task, forces an immediate `client.state` publish on handoff and frame arrival, waits for opened apps to present a stable frontmost window (`waitForOpenReady` + `open_response_timeout_s = 6.0`), and keeps focus in the opened app on clean `done` in Drive/Background instead of jumping back to Kamfall.
- **Reliable Pause / Resume / Stop:** Fixed own-UI click filtering (`ClientSession.pointHitsOwnUI`), ignored stale `active` records from prior sessions, added Pause to the overlay pill, clamped confirmation countdowns to 3–10 s, and fixed `Stop` to reset the overlay cleanly to idle instead of a yellow paused pill.
- **UI clarity & scaling:** Simplified `MainWindowView` with a non-shape-shifting `Start` button and explicit `Working` / `Paused` action banners (`Pause` / `Resume` / `Clear`), fixed disabled button contrast and `"Background"` segment truncation, widened the History sidebar with flexible action rows, and aligned Settings segmented pickers and login-item notes.
- **Diagnostics:** Replaced generic `"command failed or denied"` stop reasons with verb + error/verdict reason (never including typed text) and added safe stderr confirmation/command outcome diagnostics.
- **Tests:** Added `tests/test_runtime_fixes.py`, `app/Tests/FreefallAppTests/AutomationControlsTests.swift`, and `app/Tests/FreefallClientTests/SecureFieldRetryTests.swift`.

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
