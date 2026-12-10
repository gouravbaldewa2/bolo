#!/bin/bash
# Builds build/Bolo.app and the test runner. Does not start the app.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
FRAMEWORKS="-framework Cocoa -framework AVFoundation -framework ApplicationServices -framework Carbon \
  -framework CoreAudio -framework CoreMedia -framework QuartzCore -framework ScreenCaptureKit -framework UserNotifications -framework AVKit -framework NaturalLanguage -framework CoreText -framework UniformTypeIdentifiers"
FLAGS="-fobjc-arc -O2 -Wall -Wno-unused-function -mmacosx-version-min=14.4"

APP=build/Bolo.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp src/Info.plist "$APP/Contents/Info.plist"
cp icon/Bolo.icns "$APP/Contents/Resources/Bolo.icns"
mkdir -p "$APP/Contents/Resources/Fonts"
cp fonts/*.ttf fonts/OFL-*.txt "$APP/Contents/Resources/Fonts/"
mkdir -p "$APP/Contents/Resources/Art"
ls art/*.png >/dev/null 2>&1 && cp art/*.png "$APP/Contents/Resources/Art/"
mkdir -p "$APP/Contents/Resources/Coach"
ls coach/*.mp3 >/dev/null 2>&1 && cp coach/*.mp3 "$APP/Contents/Resources/Coach/"
mkdir -p "$APP/Contents/Resources/Demos"
ls demos/*.mp4 >/dev/null 2>&1 && cp demos/*.mp4 "$APP/Contents/Resources/Demos/"
clang $FLAGS $FRAMEWORKS src/BoloCore.m src/Hub.m src/main.m -o "$APP/Contents/MacOS/Bolo"
# The voiceprint helper links the speech library Bolo downloads for telling voices apart. Without that
# download there is nothing to link, and room mode just numbers every voice instead of finding yours.
# No rpath: the library sits under each user's own home folder, so Bolo points the helper at it when it runs it.
SHERPA="$HOME/Library/Application Support/Bolo/speakers/sherpa-onnx-v2.0.4-osx-arm64-shared"
if [ -f "$SHERPA/include/sherpa-onnx/c-api/c-api.h" ]; then
  clang -O2 -Wall tools/voiceprint.c -I"$SHERPA/include" -L"$SHERPA/lib" -lsherpa-onnx-c-api -o "$APP/Contents/MacOS/bolo-voiceprint"
  cp "$APP/Contents/MacOS/bolo-voiceprint" build/bolo-voiceprint
fi
# macOS ties permissions to the app's signature. An ad-hoc one changes on every build, so each
# update loses Accessibility and Input Monitoring. With the local certificate from
# scripts/make-signing-cert.sh the signature stays the same and the permissions stick.
SIGN_ID="Bolo Local Signing"
HELPER="$APP/Contents/MacOS/bolo-voiceprint"
if security find-certificate -c "$SIGN_ID" >/dev/null 2>&1 && { [ ! -f "$HELPER" ] || codesign --force --sign "$SIGN_ID" "$HELPER" >/dev/null 2>&1; } \
   && codesign --force --sign "$SIGN_ID" "$APP" >/dev/null 2>&1; then
  echo "Signed with $SIGN_ID"
else
  [ -f "$HELPER" ] && codesign --force --sign - "$HELPER" >/dev/null 2>&1
  codesign --force --sign - "$APP" >/dev/null 2>&1
  echo "Signed ad hoc (run scripts/make-signing-cert.sh once so permissions survive updates)"
fi

clang $FLAGS -framework Foundation -framework NaturalLanguage src/BoloCore.m tests/core_tests.m -Isrc -o build/core_tests
echo "Built $PWD/$APP"

# ./build.sh install also copies it to ~/Applications, where System Settings can find it.
if [ "${1:-}" = "install" ]; then
  mkdir -p ~/Applications
  ditto "$APP" ~/Applications/Bolo.app
  echo "Installed ~/Applications/Bolo.app"
fi
