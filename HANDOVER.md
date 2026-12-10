# Bolo: a handover guide for non-technical people

This guide assumes you have never used Terminal or written code. You don't need to. You'll copy a couple of lines, paste one long message into Claude Code, and Claude does the rest while explaining each step.

Set aside about 30 minutes. Most of that is waiting for downloads.

## What Bolo does

Bolo is a Mac app that lives in your menu bar.

- **Dictation.** Hold a key, speak, let go, and your words appear wherever your cursor is: email, Slack, a doc, anywhere. It works in English, Hindi or a mix of both.
- **Meeting notes.** When a call starts on Zoom, Teams, Meet, FaceTime, WhatsApp and others, Bolo asks whether you want notes. Nothing records unless you say yes. You get a transcript and a summary.
- **A speaking coach.** After a meeting, Bolo tells you how you came across and what to try next time. It learns your patterns over time.
- **A voice gym.** Short daily exercises for pace, clarity and confidence, with drawings and voice guidance.

Speech is turned into text **on your Mac**. Your audio never leaves the computer. Summaries and coaching are written by Claude, through your own Claude Code account.

## Before you start: will it run on my Mac?

Check these first. Click the Apple menu (top left of the screen) and choose **About This Mac**.

| You need | How to check | Why |
|---|---|---|
| A Mac with Apple Silicon (M1, M2, M3, M4 or later) | "Chip" says Apple M-something | Bolo's speech engine is set up for Apple Silicon. On an older Intel Mac it won't find its tools and would be very slow even if it did. |
| macOS 14.4 (Sonoma) or newer | "macOS" line shows 14.4 or higher | Recording the other side of a call needs a feature Apple added in 14.4. |
| At least 8 GB of memory, ideally 16 GB or more | "Memory" line | The speech model sits in memory while you dictate. More memory keeps everything else smooth. |
| About 2 GB of free disk space | Apple menu > System Settings > General > Storage | The speech model alone is about 550 MB. |
| A paid Claude plan (Pro or Max) | claude.ai > Settings | Claude Code, which writes summaries and coaching, needs one. |
| A working microphone | Any Mac's built-in mic is fine | |

**Hardware limits, plainly:**

- **Mac only.** There is no Windows, Linux, iPhone or Android version.
- **Intel Macs are not supported.**
- **8 GB Macs** should work, but the first dictation after a break can take a few seconds while the model loads. Bolo was built and tested on an M4 Pro with 24 GB.
- **Meeting notes need macOS 14.4+.** On older macOS, dictation might still build, but meetings won't capture the other people's voices.
- **Bluetooth headsets** can drop microphone quality during calls. That's a macOS limit, not a Bolo one. Wired or built-in mics give better transcripts.

## What gets installed

Claude Code installs all of this for you. Here's what each piece is, so nothing comes as a surprise.

| Thing | What it is | Size | Cost |
|---|---|---|---|
| Claude Code | Claude, in Terminal. It installs Bolo for you and later writes your meeting summaries and coaching. | Small | Needs a paid Claude plan |
| Xcode Command Line Tools | Apple's free tools for turning code into an app | About 1 to 2 GB | Free |
| Homebrew | A free, widely used installer for Mac tools | Small | Free |
| whisper.cpp | The speech-to-text engine that runs on your Mac | Small | Free |
| Whisper "large-v3-turbo" model | The file that knows how speech sounds | About 550 MB | Free |
| Voice splitter (optional) | sherpa-onnx and two small models that tell the voices on a call apart, so notes say Others 1, Others 2 and so on instead of lumping everyone together. Phone on speaker needs it too. | About 66 MB | Free |
| Bolo | The app itself, built on your Mac | About 50 MB | Free |
| A signing certificate (optional but recommended) | A private ID card for Bolo on your Mac, so macOS remembers its permissions after updates | Tiny | Free |

## Step 1: install Claude Code

1. Open **Terminal**: press Cmd + Space, type `Terminal`, press Return.
2. Copy this line, paste it into Terminal, and press Return:

   ```bash
   curl -fsSL https://claude.ai/install.sh | bash
   ```

3. When it finishes, type `claude` and press Return. Follow the steps to sign in with your Claude account.

## Step 2: paste this prompt into Claude Code

With Claude Code open in Terminal, copy everything in the box below and paste it in as one message.

```text
Please install the Bolo Mac app for me from https://github.com/gouravbaldewa2/bolo. I'm not technical, so explain each step in one plain sentence before you do it, and tell me clearly whenever I need to type my Mac password or click something.

Do these in order, skipping anything that's already installed:
1. Check my Mac has Apple Silicon and macOS 14.4 or newer. If not, stop and tell me Bolo won't run here.
2. Install Apple's Xcode Command Line Tools (xcode-select --install) and wait for me to finish the pop-up.
3. Install Homebrew from brew.sh if it's missing. It will ask for my Mac password; tell me that's expected.
4. Run: brew install whisper-cpp
5. Make the folder ~/models/whisper-ggml and download https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin into it (about 550 MB). Show progress.
6. Set up the voice splitter. Make the folder "~/Library/Application Support/Bolo/speakers" and, inside it, download and unpack these (about 66 MB in all):
   - https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.4/sherpa-onnx-v2.0.4-osx-arm64-shared.tar.bz2 (unpack it, keeping its folder)
   - https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-segmentation-models/sherpa-onnx-pyannote-segmentation-3-0.tar.bz2 (unpack it, keeping its folder)
   - https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/wespeaker_en_voxceleb_resnet34.onnx (leave it as it is)
   Then delete the two .tar.bz2 files you downloaded.
7. Clone the repo into ~/bolo.
8. Run scripts/make-signing-cert.sh from that folder. It asks for my Mac password once, so macOS remembers Bolo's permissions after future updates.
9. Run ./build.sh install, then open ~/Applications/Bolo.app.
10. Tell me Bolo's setup window should now be open, and that I should follow it.

If anything fails, explain what went wrong in plain English and try to fix it before moving on.
```

## Step 3: Bolo's setup window

When Bolo opens for the first time, a setup window walks you through two short steps, plus an optional third.

**Tell Bolo about you.**

- Your name, so the coach can talk to you.
- What best describes you: Business owner, Self-employed, Freelancer or Other. If you pick Other, type what you do.
- The language you speak in. English is the default. Pick Hinglish if you mix Hindi and English.
- What you'd like to get better at (optional), for example "running meetings" or "getting to the point".

You can change all of this later in **Settings > About you**.

**Let Bolo in.** macOS protects your Mac by asking before any app can listen or type. Bolo needs four permissions. Click **Allow** next to each one, and a green tick appears once it's on.

| Permission | Why Bolo needs it |
|---|---|
| Microphone | To hear you when you dictate or practise |
| Accessibility | To type your words into the app you're using |
| Input Monitoring | To notice when you hold the dictation key |
| Screen & System Audio Recording | To hear the other side of a call for meeting notes. Bolo never saves your screen. |

If macOS says **"Quit & Reopen"**, click it. Bolo comes straight back to the same screen.

**Tell voices apart (optional).** If the voice splitter isn't on your Mac yet, the last step offers it. Click **Download** (about 66 MB) and meeting notes will say which person said what instead of putting everyone else under "Others". You can carry on while it downloads, or click **Skip for now** and add it later with the prompt in "Adding the voice splitter to a Bolo you already have" below. If you used the install prompt above, it's already there and this step doesn't appear.

## Adding the voice splitter to a Bolo you already have

If you installed Bolo before this step was in the guide, or you downloaded `Bolo.zip` from Releases, your meeting notes call everyone else on the call "Others". To have Bolo tell them apart, open Terminal, type `claude`, press Return, and paste this:

```text
Please set up the voice splitter for my Bolo app. I'm not technical, so explain each step in one plain sentence before you do it.

1. Make the folder "~/Library/Application Support/Bolo/speakers" and, inside it, download and unpack these (about 66 MB in all):
   - https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.4/sherpa-onnx-v2.0.4-osx-arm64-shared.tar.bz2 (unpack it, keeping its folder)
   - https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-segmentation-models/sherpa-onnx-pyannote-segmentation-3-0.tar.bz2 (unpack it, keeping its folder)
   - https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/wespeaker_en_voxceleb_resnet34.onnx (leave it as it is)
   Then delete the two .tar.bz2 files you downloaded.
2. If the folder ~/bolo exists, I built Bolo from its code: quit Bolo, run "./build.sh install" in ~/bolo so the Phone on speaker helper gets built, then open ~/Applications/Bolo.app. If ~/bolo doesn't exist, I'm using the downloaded app, which already has the helper: just quit and reopen Bolo.
3. Tell me it's done, and that new meetings will now show Others 1, Others 2 and so on.
```

Only meetings recorded after this get split. Older ones keep "Others" for everyone else.

## Using Bolo day to day

- **Dictate:** hold the dictation key (Fn + R by default), speak, let go.
- **Hands-free:** while holding the key, tap Space. Let go and keep talking. Press the key again to finish.
- **Meeting notes:** when a call starts, Bolo asks. Say yes and notes land in `Documents/Bolo Notes`.
- **Phone on speaker:** taking the call on your phone? Put it on speaker near the Mac and click **Phone on speaker** in Meetings. Bolo listens through the Mac's mic and works out which voice is yours. Needs the voice splitter.
- **Name the voices:** click a label like "Others 2" in a meeting to hear them and give them a name. The name shows across that meeting's transcript, summary and action items.
- **Change the key and other settings:** click the gear icon in Bolo's window.

## Privacy and usage counts

- Audio and transcripts stay on your Mac.
- Summaries and coaching go through your own Claude Code account. Personal calls are never coached.
- Bolo sends **anonymous usage counts** to its maker, to count how many people use it: that the app opened, which features were used that day, plus your app version, macOS version, chip and memory. It never sends your name, words, audio, transcripts or setup answers. Each Mac gets a random ID that isn't linked to you. Turn it off any time in **Settings > About you > Share anonymous usage counts**.

## When something goes wrong

| Problem | Fix |
|---|---|
| Holding the key just types the letter | Accessibility or Input Monitoring is off. Open Bolo, click the warning strip's Allow button, and switch Bolo on. If it's already on, switch it off and on again. |
| "Whisper not found" | Ask Claude Code: "Bolo says whisper isn't found, please fix it." |
| Meeting notes only have my voice | Screen & System Audio Recording is off. Turn it on in System Settings > Privacy & Security. |
| No summary or coaching | Claude Code isn't signed in. Open Terminal, type `claude`, and sign in again. |
| Everyone else on the call shows as "Others" | The voice splitter isn't set up. See "Adding the voice splitter to a Bolo you already have" above. |
| Permissions keep switching off after updates | Step 8 of the install prompt was skipped. Ask Claude Code to run `scripts/make-signing-cert.sh` in `~/bolo`, then rebuild. |

For anything else, open Terminal, type `cd ~/bolo && claude`, and describe the problem in your own words.

## Updating Bolo later

Open Terminal and paste:

```bash
cd ~/bolo && git pull && ./build.sh install
```

Then reopen Bolo from your Applications folder.

## Credits

- Fonts: Bricolage Grotesque and Figtree, under the SIL Open Font License (see `fonts/`).
- Speech recognition: whisper.cpp and OpenAI's Whisper model.
- Telling voices apart: sherpa-onnx from the k2-fsa project, with the pyannote segmentation 3.0 and WeSpeaker ResNet34 models.
- Coach voice clips were generated with ElevenLabs.
- Built by Gourav with Claude Code.
