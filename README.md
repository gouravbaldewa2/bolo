# Bolo

**New here, or not technical?** Start with [HANDOVER.md](HANDOVER.md). It covers what to install, a copy-paste install prompt for Claude Code, and which Macs Bolo runs on.

Hold a key, speak, let go, and your words appear wherever the cursor is. Speech-to-text runs on this Mac with whisper.cpp, so no audio leaves the machine. When a call starts, Bolo asks before taking any notes.

## Using it

- **Dictate:** hold **Fn + R**, speak, release R. R on its own types the letter as usual.
- **Hands-free:** while holding Fn + R, press **Space**. You can let go and keep talking. Press Fn + R again to finish.
- **Cancel:** Esc while recording.
- **Paste the last dictation again:** Ctrl+Cmd+V, or use the menu bar icon.
- **Floating bar:** drag it anywhere and let go. It snaps to the nearest bottom, left or right edge and stays there.
- **Dock:** while Bolo is open, right-click its Dock icon and choose Options > Keep in Dock.
- **If typing fails:** a card shows the text with a **Copy** button, and the text is left on your clipboard so Cmd+V works. "Copy last transcript" is always in the menu bar.
- **Meetings:** when Zoom, Teams, FaceTime, WhatsApp, Slack, Discord, Webex or a browser has been using the microphone for a few seconds, a card asks: *Take notes*, *Not this one*, or *Never for this app*. Ignoring it means no recording. Once notes are running, the menu bar shows a red "Notes" label. When the call ends, Bolo asks whether to stop, and stops on its own after 30 seconds.
- **Notes** are saved in `~/Documents/Bolo Notes/<date> <app>/`: `transcript.md` (Me and Others, with timestamps), `summary.md` (if the Claude summary is on), and the two audio files.

## First run: permissions

macOS will ask for these. Bolo needs all four:

| Permission | Why |
|---|---|
| Microphone | To hear you |
| Accessibility | To paste at the cursor |
| Input Monitoring | To notice the hotkey |
| Screen & System Audio Recording | Meetings only, so the other people on the call are in the transcript |

Bolo's first-run setup window asks for each one in turn. If you run `scripts/make-signing-cert.sh` once, macOS keeps these permissions across updates; without it, macOS may ask again after each rebuild.

## Settings

Click **Settings** at the bottom of the Bolo window. It opens Claude Code in Terminal, inside Bolo's settings folder; tell it what to change ("use Fn as my hotkey") and it edits the settings for you. Then choose *Reload settings* from the menu bar icon. The main settings:

- `hotkey`: `"fn+r"` (default), `"r"` (hold R alone), `"fn"`, `"right_option"` or `"right_command"`
- `language`: `"en"`, `"hi"`, `"hinglish"` or `"auto"`
- `model`: path to the Whisper model (now `~/models/whisper-ggml/ggml-large-v3-turbo-q5_0.bin`)
- `dictionary`: names and terms to spell correctly
- `replacements`: fix recurring mistakes, e.g. `"whisper flow": "Wispr Flow"`
- `summarizeWithClaude`: `true` or `false`

## Rebuilding

```bash
./build.sh
```

```bash
./build/core_tests --whisper
```

## Download

Grab the latest `Bolo.zip` from [Releases](https://github.com/gouravbaldewa2/bolo/releases). You still need whisper.cpp, the Whisper model and Claude Code; [HANDOVER.md](HANDOVER.md) covers them.

**macOS will warn you the first time you open it.** Bolo isn't notarized by Apple yet, so macOS says it can't check the app. That's expected. Click **Done**, then go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to the message about Bolo. You only need to do this once.

## Contributing

Bolo is open source under the [MIT licence](LICENSE). The bundled fonts in `fonts/` keep their own SIL Open Font License. Bug reports, ideas and pull requests are welcome; [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build it, test it and send a change.
