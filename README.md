# Bolo

**New here, or not technical?** Start with [HANDOVER.md](HANDOVER.md). It covers which Macs Bolo runs on, the easy download, and a copy-paste install prompt for Claude Code or Codex.

Hold a key, speak, let go, and your words appear wherever the cursor is. Speech-to-text runs on this Mac with whisper.cpp, so no audio leaves the machine. When a call starts, Bolo asks before taking any notes.

## Using it

- **Dictate:** hold **Fn + R**, speak, release R. R on its own types the letter as usual.
- **Hands-free:** while holding Fn + R, press **Space**. You can let go and keep talking. Press Fn + R again to finish.
- **Cancel:** Esc while recording.
- **Paste the last dictation again:** Ctrl+Cmd+V, or use the menu bar icon.
- **Floating bar:** drag it anywhere and let go. It snaps to the nearest bottom, left or right edge and stays there. Hover over a button to see its name and shortcut.
- **Dock:** while Bolo is open, right-click its Dock icon and choose Options > Keep in Dock.
- **If typing fails:** a card shows the text with a **Copy** button, and the text is left on your clipboard so Cmd+V works. "Copy last transcript" is always in the menu bar.
- **Meetings:** when Zoom, Teams, FaceTime, WhatsApp, Slack, Discord, Webex or a browser has been using the microphone for a few seconds, a card asks: *Take notes*, *Not this one*, or *Never for this app*. Ignoring it means no recording. Once notes are running, the menu bar shows a red "Notes" label. When the call ends, Bolo asks whether to stop, and stops on its own after 30 seconds.
- **Phone on speaker:** taking the call on your phone? Put it on speaker near the Mac and click **Phone on speaker** in Meetings, or pick *Start notes for a phone on speaker* from the menu bar. Bolo records the room with the Mac's mic and works out which voice is yours. Needs the voice splitter (below).
- **Name the voices:** click a label like "Others 2" in a meeting's transcript, summary or action items to hear a few seconds of them and give them a name. The name shows everywhere in that meeting.
- **Action items** can be grouped by person, date, topic or type, or cut down to *Just mine*.
- **Notes** are saved in `~/Documents/Bolo Notes/<date> <app>/`: `transcript.md` (Me and Others, or Others 1, Others 2 and so on with the voice splitter, with timestamps), `summary.md` (if the Claude summary is on), and the two audio files. If the voices are split again after the notes were written, Bolo rewrites the notes so they name the same people as the transcript.

## First run: permissions

macOS will ask for these. Bolo needs all four:

| Permission | Why |
|---|---|
| Microphone | To hear you |
| Accessibility | To paste at the cursor |
| Input Monitoring | To notice the hotkey |
| Screen & System Audio Recording | Meetings only, so the other people on the call are in the transcript |

Bolo's first-run setup window lists all four; clicking one opens its page in System Settings. If you run `scripts/make-signing-cert.sh` once, macOS keeps these permissions across updates; without it, macOS may ask again after each rebuild.

## Telling voices apart (optional)

Out of the box, everyone on a call except you is "Others". With the voice splitter, Bolo separates them into Others 1, Others 2 and so on, and Phone on speaker can find your voice in a room recording.

The setup window's last step offers it: one click downloads sherpa-onnx v2.0.4 and two models (pyannote segmentation 3.0 and WeSpeaker ResNet34), about 66 MB from GitHub, into `~/Library/Application Support/Bolo/speakers/`. Everything runs on the Mac. You can skip it and add it later with the prompt in [HANDOVER.md](HANDOVER.md#adding-the-voice-splitter-to-a-bolo-you-already-have).

Once it's set up, Bolo also keeps your 12 most recent dictation clips (up to 15 seconds each) in `speakers/my-voice/`, as samples of your voice for Phone on speaker. They never leave the Mac.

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

To rehearse Phone on speaker on a saved call (it mixes both sides onto one track and checks Bolo finds you):

```bash
./build/core_tests --room "$HOME/Documents/Bolo Notes/<meeting folder>"
```

## Download

Grab the latest `Bolo.zip` from [Releases](https://github.com/gouravbaldewa2/bolo/releases). Bolo still needs whisper.cpp, the Whisper model and an AI for notes (Claude Code, Codex or Ollama). The setup window checks for each one and, for anything missing, shows the exact Terminal command to run, with a Copy button, and ticks it off once it's there. It can download the Whisper model itself. [HANDOVER.md](HANDOVER.md) has the details.

**macOS will warn you the first time you open it.** Bolo isn't notarized by Apple yet, so macOS says it can't check the app. That's expected. Click **Done**, then go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to the message about Bolo. You only need to do this once.

## Contributing

Bolo is open source under the [MIT licence](LICENSE). The bundled fonts in `fonts/` keep their own SIL Open Font License. Bug reports, ideas and pull requests are welcome; [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build it, test it and send a change.
