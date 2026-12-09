# LocalFlow

A custom, local, privacy-first **macOS (Apple Silicon)** app for instant `Fn`-key dictation, AI-formatted email dictation, automatic meeting recording, and one-click meeting summaries — using your own AI subscription CLI (`agy`, `claude`, `codex`, `gemini`) or API key (Anthropic, OpenAI, Gemini, Ollama, OpenRouter).

---

## Features

1. **Desktop Hub**
   * **Home:** live metrics (words dictated, WPM speed, estimated time saved, daily streak) + a **searchable history of all your transcriptions** grouped by *Today / Yesterday / Last 7 days*, with target app tags, one-click copy, and favorites.
   * **Personal dictionary:** add proper nouns, acronyms, or automatic text replacements injected into Whisper context and applied as post-processing.
   * **Voice snippets:** map a short trigger phrase (e.g., *"my calendar"*, *"email signature"*) to a full text block that expands automatically when dictated.
   * **Stats:** 14-day activity chart and breakdown of the apps you dictate into most (100% local).

2. **Instant `Fn`-key dictation (no word limits)**
   * **Hold `Fn`** → a floating pill appears at the bottom with live audio bars → speak → **release `Fn`** → transcribes locally (**Cohere Transcribe 2.0 / 2.0 Nano on MLX** or **Whisper Metal**) and pastes directly into your focused text field.
   * **Double-tap `Fn`** → hands-free mode (single tap to stop).
   * Shortcut protection: pressing `Fn + Delete` or another key while holding `Fn` cancels dictation cleanly.
   * Switch between **Cohere Transcribe 2.0 Nano (MLX, ~560 MB)**, **Cohere Transcribe 2.0 (MLX, ~2.57 GB)** (with **Clean** or **Verbatim** modes), and **Whisper `large-v3-turbo` (Metal)** (100+ languages incl. Catalan) in **Settings → Motor IA**.
   * Customize the trigger key (`Fn`, `Right Option`, `Right Command`) and language in **Settings**.

3. **AI Email Mode (bring your own AI subscription or API key)**
   * **Dedicated email hotkey (`Right Option ⌥` by default, configurable or disableable):** hold to dictate (or double-tap for hands-free) → transcribes locally, then passes the transcript through your configured AI provider to strip fillers/pauses, add proper paragraphs, punctuation, parentheses, and natural connectors before pasting a ready-to-send work email.
   * **One-click ✨ Email formatting in History & Menu Bar:** convert any previous dictation into a polished email and copy it to the clipboard (with `↩` undo to restore the original raw transcript).
   * **Tone switcher & customizable prompt:** toggle between **Formal** and **Profesional cercano**, customize the email prompt, and optionally set a fast model override in **Settings → Dictado**.
   * **Personal dictionary awareness:** enabled dictionary terms are also provided as spelling hints to the AI provider.
   * **Graceful fallback:** if your AI provider is unavailable or offline, LocalFlow automatically falls back to pasting and saving the raw local transcript so you never lose a dictation.

4. **Automatic meeting detection & dual-track recording**
   * Automatically detects when you join **Google Meet, Slack Huddle, Zoom, Microsoft Teams, FaceTime, Discord, or Webex** (no virtual audio drivers and no bots joining your call).
   * Dual-track capture (works with AirPods too): **your microphone** + **system audio via `ScreenCaptureKit`** (converted natively with macOS `afconvert`, no `ffmpeg` required).
   * Merges both tracks chronologically into Markdown notes saved in `~/Documents/LocalFlow/Meetings/`.
   * Also includes a manual record button for in-person meetings or any other app.

5. **One-click meeting summaries & flexible AI providers**
   * Configure your preferred AI provider in **Settings → Reuniones & IA** (with a one-click **Test connection** button):
     * **Subscription CLIs (no extra API cost):** **Antigravity (`agy`)**, **Claude Code (`claude`)** (Claude Pro/Max), **Codex (`codex`)** (ChatGPT Plus/Pro), and **Gemini CLI (`gemini`)**.
     * **API Key / Local LLM (stored securely in macOS Keychain):** **Anthropic API**, **OpenAI / OpenAI-compatible** (ChatGPT, **Ollama**, LM Studio, OpenRouter), and **Google Gemini API**.
   * From **Meeting Notes**, click **✨ Resumir** to generate a structured summary (*Executive Summary, Key Points, Decisions, and Action Items*) saved directly into the same `.md` file.
   * Also available from the terminal (`agy`):
     ```bash
     ./scripts/summarize_meeting.sh ~/Documents/LocalFlow/Meetings/<note>.md
     ```

---

## Installation (macOS)

### Option A: `.dmg` installer (no Terminal, Homebrew, or Xcode needed)
1. Download **`LocalFlow.dmg`** from [GitHub Releases](https://github.com/jcondominas/localwhisper/releases/latest) *(or build it yourself with `./scripts/build_dmg.sh`)*.
2. Open **`LocalFlow.dmg`** and drag **`LocalFlow.app`** into **`Applications`**.
3. Open **LocalFlow** from Applications.
   > **First launch (macOS Gatekeeper):** Because the app is not notarized with a paid Apple Developer account, macOS will warn about an unverified developer the first time. Go to **System Settings → Privacy & Security** and click **Open Anyway** (one time only).
4. On the **Home** screen, click **"Install Cohere Nano (1 click)"** — the app automatically downloads the MLX runtime and **Cohere Transcribe 2.0 Nano (~560 MB)** with zero Homebrew, Xcode, `git`, or `ffmpeg` required.

### Option B: Clone & build from source (1 command)

#### Prerequisites
* **macOS 14+** (Apple Silicon M1/M2/M3/M4 recommended for MLX/Metal acceleration).
* **Homebrew** ([brew.sh](https://brew.sh)).
* **Xcode Command Line Tools** (`xcode-select --install`).
* *(Optional, only for AI Email Mode & meeting summaries)*: any supported subscription CLI (`agy`, `claude`, `codex`, `gemini`) **or** an API key (Anthropic, OpenAI, Gemini, OpenRouter) / local Ollama endpoint. Dictation and meeting transcription work 100% locally without any AI provider.

#### Clone & run setup
```bash
git clone https://github.com/jcondominas/localwhisper.git
cd localwhisper
./scripts/setup.sh
```

`setup.sh` handles everything automatically:
1. Installs `whisper-cpp` and `uv` via Homebrew (if missing).
2. On **Apple Silicon**, creates the Python 3.11 MLX environment (`mlx-audio`) and pre-downloads **Cohere Transcribe 2.0 Nano (~560 MB)**, enabled by default.
3. Also downloads **Whisper `large-v3-turbo` (~574 MB)** as an automatic fallback (e.g., for Catalan or languages outside Cohere's 14 supported languages).
4. Builds and bundles `LocalFlow.app`.
5. Installs `LocalFlow.app` into `/Applications/` and launches it.

*(If you later want the larger **Cohere Transcribe 2.0** 2.57 GB model, just select it in **Settings → Motor IA** and it downloads automatically.)*

---

### Grant macOS permissions (first time only)

Click the **LocalFlow waveform icon** in the macOS menu bar:

1. **Microphone:** click **Enable** on the orange banner (or in *Settings → Permissions*) to dictate and record your voice.
2. **Accessibility:** click **Enable** → opens *System Settings → Privacy & Security → Accessibility* → toggle **LocalFlow** on (if missing, click **`+`** and add `/Applications/LocalFlow.app`). Required to detect the global `Fn` key and paste text into the active input.
3. **Screen & System Audio Recording:** go to *Settings → Permissions* and click **Enable**. Required to capture other participants' audio in Google Meet, Slack, or Zoom.
4. **Disable the `Fn` (Globe) emoji picker:** go to *System Settings → Keyboard* and set **"Press 🌐 key to"** to **"Do Nothing"**.

### Optional: Launch at login
Go to *System Settings → General → Login Items & Extensions* → **Open at Login** → click **`+`** and add `/Applications/LocalFlow.app`.

---

## Updating from source

```bash
cd localwhisper
git pull
./scripts/setup.sh
```

> **macOS permissions note when rebuilding:** If you modify the code and rebuild frequently, run `./scripts/create_signing_cert.sh` once to create a persistent local code-signing certificate (`LocalFlow Dev`). From then on, `build_app.sh` signs with that certificate so macOS **won't reset your permissions on every rebuild**.
> If you build ad-hoc without a persistent certificate and Accessibility stops responding after an update, reset it with:
> ```bash
> tccutil reset Accessibility com.localflow.app && pkill LocalFlow && sleep 1 && open /Applications/LocalFlow.app
> ```

---

## Project structure

* `Sources/LocalFlow/Core/HotkeyMonitor.swift` — Global hotkey monitor for normal dictation (`Fn`) and dedicated AI Email dictation (`Right Option ⌥`), supporting press-and-hold & double-tap hands-free.
* `Sources/LocalFlow/Core/AIProviderClient.swift` — Unified multi-provider AI client supporting subscription CLIs (`agy`, `claude`, `codex`, `gemini`) and direct HTTP APIs (Anthropic, OpenAI/Ollama/OpenRouter, Google Gemini) with automatic PATH/NVM binary discovery.
* `Sources/LocalFlow/Core/KeychainHelper.swift` — macOS Keychain storage for AI provider API keys.
* `Sources/LocalFlow/Core/AntigravityEmailFormatter.swift` — AI formatter that turns raw voice dictations into structured work emails with selectable tone, personal dictionary hints, and custom prompt.
* `Sources/LocalFlow/Core/CohereServerManager.swift` — Local **Cohere Transcribe 2.0 / Nano** server manager via `mlx-audio` (Apple Silicon MLX).
* `Sources/LocalFlow/Core/WhisperServerManager.swift` — Local `whisper-server` (Metal GPU) manager with silence/hallucination filtering.
* `Sources/LocalFlow/Core/TranscriptionManager.swift` — Unified router between Cohere MLX and Whisper (with automatic fallback for unsupported languages).
* `Sources/LocalFlow/Core/MeetingDetector.swift` — Automatic meeting detection for Google Meet, Slack Huddle, Zoom, Teams, FaceTime, Discord, and Webex.
* `Sources/LocalFlow/Core/MeetingRecorder.swift` — Dual-track recording (`AVAudioRecorder` + `ScreenCaptureKit`), native `afconvert` conversion, and chronological merging.
* `Sources/LocalFlow/Core/AntigravitySummarizer.swift` — Meeting summarizer with hierarchical map-reduce chunking for long meetings.
* `Sources/LocalFlow/UI/` — Menu bar popover, floating HUD pill, Hub dashboard, Meeting Notes, and Settings.
* `scripts/` — `setup.sh`, `download_model.sh`, `install_cohere_mlx.sh`, `cohere_mlx_server.py`, `build_app.sh`, `build_dmg.sh`, and `summarize_meeting.sh`.

---

## License

**[The Unlicense](LICENSE)** (public domain): do literally whatever you want with this code — use it, copy it, modify it, break it, redistribute it. It was built by AI and is provided *as is*, with no warranties or liability of any kind.
