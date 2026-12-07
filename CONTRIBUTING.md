# Contributing to Bolo

Thanks for wanting to help. Bug reports, ideas and code changes are all welcome, and you don't need to be an expert to send any of them.

## Not a coder? You can still help

- **Report a bug:** open an issue with the "Bug report" template. Your Mac's chip and macOS version matter a lot, so please include them.
- **Suggest an idea:** use the "Feature idea" template. Tell us the problem you hit, not just the fix you'd like.
- **Improve the words:** if a button, message or the handover guide confused you, say so in an issue. Clear language is part of the product.

## Setting up for development

You need everything in [HANDOVER.md](HANDOVER.md): an Apple Silicon Mac on macOS 14.4+, Xcode Command Line Tools, Homebrew, `whisper-cpp`, the Whisper model in `~/models/whisper-ggml/`, and Claude Code.

```bash
git clone https://github.com/gouravbaldewa2/bolo.git
cd bolo
scripts/make-signing-cert.sh   # once per Mac, so permissions survive rebuilds
./build.sh                     # builds build/Bolo.app and the tests
./build/core_tests             # should end with "ALL PASSED"
./build.sh install             # copies the app to ~/Applications
```

## How the code is laid out

| File | What lives there |
|---|---|
| `src/BoloCore.m` | Everything without a window: settings, Whisper, Claude prompts, coaching, the voice gym's lessons. Most tests cover this file. |
| `src/Hub.m` | The main window: pages, Settings, the setup window, the voice gym screens. |
| `src/main.m` | The app itself: the hotkey, recording, pasting text, meeting detection. |
| `tests/core_tests.m` | Tests for BoloCore. Add one for anything you change there. |
| `build.sh` | Builds and signs the app. |

Bolo is written in **Objective-C**, built with `clang` directly (no Xcode project). Please keep it that way: it builds on Macs where Swift tooling is broken, and it keeps the build to one short script.

## Checking UI changes without clicking around

The window can be rendered to PNG files without launching the app:

```bash
clang -fobjc-arc -O0 -Wall -Wno-unused-function -mmacosx-version-min=14.4 -DBOLO_PREVIEW \
  -framework Cocoa -framework AVFoundation -framework AVKit -framework ApplicationServices -framework Carbon \
  -framework CoreAudio -framework CoreMedia -framework QuartzCore -framework ScreenCaptureKit -framework UserNotifications \
  -framework NaturalLanguage -framework CoreText -framework UniformTypeIdentifiers \
  src/BoloCore.m src/Hub.m src/main.m -o build/pill-preview-tool
BOLO_UI_PREVIEW=1 ./build/pill-preview-tool
```

Images land in `build/pill-preview/`, in light and dark mode. Add `BOLO_SETUP_PREVIEW=1` to include the first-run setup window. Please attach before and after images to any pull request that changes the look.

## House style

- **Plain language** in everything people read. Short sentences, sentence case, no jargon.
- **No em dashes** in UI text or prompts. `BoloHumanStyle()` holds the full list of writing rules the coach follows, and UI text follows them too.
- **Comments explain why**, not what. If the code says it already, skip the comment.
- **Privacy first.** Audio and transcripts never leave the Mac except through the user's own AI engine. Never add anything to the usage counts beyond what `BoloAnalyticsPayload` sends today; a test checks this.

## Sending a change

1. Fork the repo and make a branch for your change.
2. Make it, then run `./build.sh` and `./build/core_tests`. Both must succeed.
3. Open a pull request saying what you changed and why, with screenshots for anything visual.
4. Keep each pull request to one idea. Small ones get reviewed faster.

By contributing you agree that your work is shared under the project's [MIT licence](LICENSE).
