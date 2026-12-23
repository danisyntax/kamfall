# Kamfall

**Kamfall** is a local-first macOS AI computer-use assistant forked from the open-source
[Freefall](https://github.com/walidboulanouar/freefall) project (MIT License). It turns spoken or typed
requests into verified macOS actions (Accessibility + CGEvent), plans with any supported model
(including native **OpenCode Go**, **OpenCode Zen / Console**, generic OpenCode-compatible gateways,
OpenAI-compatible endpoints, and Freefall's existing providers), and can transcribe voice 100% offline
with **NVIDIA Parakeet TDT 0.6B v3** on Apple Silicon.

Kamfall v0.1 keeps all upstream Freefall copyright notices and the MIT license (`LICENSE`).

## Install

**Security:** the only official downloads are the release assets at [https://github.com/walidboulanouar/freefall/releases](https://github.com/walidboulanouar/freefall/releases), the one-line installer from [https://walidboulanouar.github.io/freefall](https://walidboulanouar.github.io/freefall/) (the `install.sh` command below) or [freefall.run](https://freefall.run). Upstream Freefall releases are published there; this fork's local build is `app/build/Kamfall.app` (see Build below). Check each upstream download against the release's `SHA256SUMS` before you install it. Copies of the upstream README elsewhere may point to other files: report a look-alike repo or site in [an issue](https://github.com/walidboulanouar/freefall/issues).

```bash
curl -fsSL https://walidboulanouar.github.io/freefall/install.sh | sh
```

Upstream download badge: [Freefall for macOS](https://github.com/walidboulanouar/freefall/releases/latest/download/Freefall-macOS.dmg)

## Highlights

- **Native OpenCode integration** — no external Ollama-impersonating proxy needed.
  - OpenCode Go: `https://opencode.ai/inference/go` (`/openai/v1/chat/completions`, `/v1/models`), key `OPENCODE_API_KEY`, stable `x-opencode-session` per task, identifying `User-Agent`.
  - OpenCode Zen/Console: `https://opencode.ai/inference` (`/openai/v1/chat/completions`, `/v1/models`).
  - Generic OpenCode-compatible server / custom OpenAI-compatible endpoint with configurable Base URL, Keychain API key, model picker/free-text, reasoning effort, timeouts, max output tokens, streaming toggle and optional custom headers.
  - Reasoning fields (`reasoning_content` / `reasoning` / `thinking`) are never executed as commands; reasoning-only replies produce a clear error. Vision and reasoning capabilities are verified from the official model list before sending screenshots or effort settings.
  - Remote providers stay remote even behind a localhost proxy; hostname alone never weakens the safety checker.
- **Deterministic, safe execution**
  - Single-flight acting lock, `action_id` ledger scoped to `(task_id, turn, index)` (at-most-once dispatch), cumulative/replayed stream guard, verified typed entry via Accessibility (`AXValue` / focused element) with duplicate-typing suppression, fresh screenshot feedback tracked by monotonic frame sequence numbers, duplicate submission guards and a progress-aware circuit breaker.
  - Stop (button, `Esc Esc`, optional global shortcut, closing the main window by default, `Cmd+Q`) immediately blocks further actions, cancels planner requests, stops capture/mic, releases held keys/buttons and dismisses overlays. `Cmd+Q` terminates the brain's whole process group (no orphan processes).
- **Standalone macOS app** — regular Dock app (`Kamfall.app`, bundle id `ai.kamfall.app`), standard menu bar (`Cmd+Q`, `Cmd+W`, `Cmd+,`), `Cmd+Tab`, Dock reopen, resizable main window with command input, voice, Start/Pause/Resume/Stop, live status chips, provider/model summary, automation mode selector, live execution timeline, recent tasks, Settings, connection and permission indicators. Optional menu-bar extra.
- **Planner reliability & diagnostics** — Settings → Advanced controls (defaults: 20 planner turns, 120 s model response timeout, 15 s connection timeout, 2 transient retries, 2 no-progress attempts), bounded exponential backoff, distinct 401/403/429/5xx messages, immediate cancellation, structured local logs with bounded retention, and UI actions: View Logs, Export Sanitised Diagnostics, Clear Logs, Test Provider Connection, Check Permissions, Restart Brain.
- **Local speech** — NVIDIA Parakeet TDT 0.6B v3 (`parakeet:v3`) alongside existing speech models. Models are stored in `~/Library/Application Support/Kamfall/models` (or reused non-destructively from Freefall's folder), downloaded with real progress, speed, ETA, pause/resume/cancel, HTTP Range resume after interruption, SHA-256 verification, storage usage display and clean deletion. Transcription runs offline with ONNX Runtime (`onnx-asr`, CPU int8, no audio sent off the Mac).
- **Sky-blue identity** — centralized Light/Dark tokens: primary `#38BDF8`, interactive `#0EA5E9`, light accent `#7DD3FC`, deep accent `#0284C7`, dark background `#111827`; semantic red/amber/green kept for stop/warnings/success.

## Build, Sign & Run

Requirements: macOS 14+ (Apple Silicon), Command Line Tools (Swift 6), Python 3.12/3.13 (or `uv`), and `make`.

```bash
# Full local setup: Python brain in .venv (with local-stt extra) + signed app
make app                       # stable local signing identity, permissions survive rebuilds
open app/build/Kamfall.app

# Faster debug build
make app-debug

# Ad-hoc signing (permissions reset on every rebuild)
make app-adhoc

# Tests
make test-python               # Python unit/regression suite
make test-swift                # Swift tests (app, client, core)
make test                      # both

# Direct bundle script (release + stable signing / Developer ID)
FREEFALL_SIGNING=stable app/scripts/bundle.sh
FREEFALL_SIGN_ID="Developer ID Application: Name (TEAMID)" app/scripts/bundle.sh
```

Kamfall's Swift targets build with **zero Swift compiler warnings**. On a Command Line Tools-only
Mac (no full Xcode), SwiftPM's internal relocatable-object step may print an `ld` notice about
`/Library/Developer/CommandLineTools/Developer/Library/Frameworks` not existing; that path is injected
by Apple's CLT toolchain into SwiftPM, is not a Kamfall build setting, and cannot be created without
root. With full Xcode or once Apple fixes the CLT layout, the notice disappears.

`make app` uses a stable local signing identity (`Kamfall Local Signing` in
`~/Library/Keychains/kamfall-signing.keychain-db`). Routine rebuilds keep Screen Recording,
Accessibility and Microphone grants. **Switching the bundle identifier (`ai.kamfall.app`) or signing
identity requires a one-time re-grant** in System Settings → Privacy & Security. Remove the local
identity with `make forget-signing`. The app is not notarized unless you sign with your own Developer ID.

No manually started Python process is needed: `Kamfall.app` starts its own brain child process (and
terminates it on quit). No external OpenCode proxy is needed.

## Permissions

On first launch allow:

1. **Screen Recording** — so Kamfall can see what it is working on and verify results.
2. **Accessibility** — so it can press buttons, type and detect user takeover.
3. **Microphone** — only when you use push-to-talk or Live.

`Settings → Privacy` and `Advanced → Check Permissions` show the current state; `freefall doctor`
also reports the app's own recorded permissions.

## Models & OpenCode Setup

Settings → Models:

1. Pick a provider (OpenCode Go, OpenCode Zen, OpenCode Server, Custom OpenAI-compatible, or existing providers).
2. Paste the API key (stored only in the macOS Keychain under service `ai.kamfall.app`; visibility toggle available). Keys are passed only to the brain child process via environment variables, never in arguments, files or logs.
3. For OpenCode Server / Custom OpenAI-compatible, set the Base URL (e.g. `http://127.0.0.1:4096/v1` or your HTTPS gateway).
4. Use **Refresh Models** to load the live model list, or type a Model ID manually.
5. Choose **Reasoning effort** where supported; capability chips show Vision, Streaming and Reasoning.
6. Use **Test Connection** for a real request to the provider's model endpoint.

Headless check:

```bash
.venv/bin/python -m freefall.cli test-provider opencode-go:deepseek-v4.1-flash
```

Config file: `~/.config/kamfall/config.toml` (falls back to `~/.config/freefall/config.toml` read-only).
Example:

```toml
provider = "opencode-go:deepseek-v4.1-flash"
reasoning_effort = "low"
model_timeout_s = 120
connect_timeout_s = 15
max_turns = 20
max_transient_retries = 2
max_no_progress = 2

[base_urls]
opencode-compatible = "http://127.0.0.1:4096/v1"

[custom_headers.opencode-compatible]
X-Trace = "kamfall"
```

## Freefall → Kamfall Migration

Migration is **non-destructive**: existing Freefall installations, settings and files are never deleted or overwritten.

- **Settings**: on first launch Kamfall copies keys from the legacy `ai.freefall.app` UserDefaults domain into `ai.kamfall.app` when missing.
- **Keychain keys**: `KeychainStore.migrateFromFreefall()` copies saved keys from service `ai.freefall.app` to `ai.kamfall.app` if missing; Freefall's items remain.
- **Brain install record**: `~/Library/Application Support/Kamfall/brain.json`; falls back to reading `.../Freefall/brain.json` if Kamfall's is absent (re-run `make app` to write the new one).
- **Config**: `~/.config/kamfall/config.toml` wins; if absent, `~/.config/freefall/config.toml` is read. The legacy file is left untouched.
- **Speech models**: new downloads go to `~/Library/Application Support/Kamfall/models`; if that folder does not exist and a Freefall models folder does, the existing models are reused in place.
- **Notifications/logs**: new logs go to `~/Library/Logs/Kamfall/brain.log`.

To migrate manually, copy your config file to `~/.config/kamfall/config.toml`, re-save keys in
Settings → Models, and optionally move/copy models to
`~/Library/Application Support/Kamfall/models`.

## Local Speech (Parakeet TDT 0.6B v3)

- Model: [`nvidia/parakeet-tdt-0.6b-v3`](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3), 25 European
  languages, automatic language selection from the system/user preference.
- Runtime decision: ONNX Runtime CPU via `onnx-asr` (int8 encoder/decoder from the pinned
  `istupakov/parakeet-tdt-0.6b-v3-onnx` conversion, SHA-256 pinned in `src/freefall/audio/local_speech.py`).
  This avoids bundling a heavy Python ML framework and runs natively on Apple Silicon arm64 wheels; Core ML
  execution providers are not reliably packaged for this model and MLX has no maintained Parakeet TDT v3
  implementation. Audio never leaves the Mac after installation. Model files are verified against their
  pinned SHA-256 hashes; interrupted downloads resume via HTTP Range from `.partial` files left by dead
  processes.
- Install from Settings → Voice or `freefall speech-model install parakeet:v3`; remove with
  `freefall speech-model remove parakeet:v3`; storage: `freefall speech-model usage`.

Note: the 670 MB model download, microphone hardware and real-time transcription must be verified manually
on an Apple Silicon Mac with network access (see final Verification Matrix in the delivery report).

## CLI

The Python package remains importable as `freefall` for compatibility; both `freefall` and `kamfall`
console entry points are provided. Useful commands:

```bash
.venv/bin/python -m freefall.cli serve                 # brain WebSocket server
.venv/bin/python -m freefall.cli doctor                # permissions/keys/models
.venv/bin/python -m freefall.cli test-provider SPEC    # real provider connection test
.venv/bin/python -m freefall.cli speech-model status
```

## Safety & Privacy

- API keys live only in the macOS Keychain (`ai.kamfall.app`).
- Typed text, screenshots, microphone audio and API keys are never logged by default; logs are
  owner-only and scrubbed of typed text. Sanitised diagnostics redact keys and quoted text.
- Remote model providers (including OpenCode reached via a localhost proxy) are always treated as remote;
  the safety checker is never weakened based on a hostname.
- The safety gate asks before risky actions; Drive uses real input with user takeover and Esc-twice stop.

## Attribution

Kamfall is a fork of Freefall. All upstream Freefall copyright notices, licenses and attribution are
preserved. See `LICENSE` (MIT) and the original project at
https://github.com/walidboulanouar/freefall.
