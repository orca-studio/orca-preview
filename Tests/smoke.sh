#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d "${TMPDIR%/}/orca-smoke.XXXXXXXX")
trap '/bin/rm -r "$temp"' EXIT
app="$temp/Smoke.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
mkdir -p "$bin" "$res"
xcrun xcstringstool compile Shared/Localizable.xcstrings --output-directory "$res"
cp Tests/Example.srt "$res/"
ditto Tests/Project "$res/Project"
echo '{}' > "$res/secret.json"
echo '{}' > "$res/Project/.hidden.json"
echo '{}' > "$res/Project/secret.json"
echo '{}' > "$res/Project/private.key"
ln -s ../../secret.json "$res/Project/assets/escape.json"
ln -s assets "$res/Project/linked"
Tests/make-clips.sh "$res"
ffmpeg -nostdin -loglevel error -f lavfi -i "anullsrc=r=48000:cl=stereo:d=1" \
    -c:a libmp3lame "$res/silent.mp3" -c:a aac "$res/silent.m4a"
ffmpeg -nostdin -loglevel error -f lavfi -i "anullsrc=r=48000:cl=stereo:d=130" \
    -c:a pcm_s16le "$res/long.wav"
ffmpeg -nostdin -loglevel error -f lavfi -i "anullsrc=r=44100:cl=stereo:d=0.48" \
    -c:a libmp3lame "$res/short.mp3" -c:a pcm_s16le "$res/short.wav"
if [[ -n "${ORCA_TEST_MP3:-}" ]]; then cp "$ORCA_TEST_MP3" "$res/short.mp3"; fi
if [[ -n "${ORCA_TEST_WAV:-}" ]]; then cp "$ORCA_TEST_WAV" "$res/short.wav"; fi
echo incomplete > "$res/broken.wav"
ffmpeg -nostdin -loglevel error -display_rotation 90 -i "$res/landscape.mp4" -c copy "$res/rotated.mp4"
echo incomplete > "$res/broken.mp4"
cp "$res/landscape.mp4" "$res/Project/assets/embedded.mp4"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleIdentifier</key><string>orca-studio.preview.smoke</string>
<key>CFBundleExecutable</key><string>Smoke</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
xcrun swiftc -parse-as-library Shared/*.swift CLI/Route.swift App/ProjectAccess.swift FinderBridge/FinderSelection.swift \
    App/OrcaPreviewApp.swift App/ContentView.swift App/FinderController.swift App/LoginItem.swift \
    App/MenuBar.swift App/SettingsView.swift App/PreviewWindow.swift App/ReaderTools.swift \
    PreviewExtension/HTMLSupport.swift PreviewExtension/SubtitleRenderer.swift PreviewExtension/JSONRenderer.swift \
    Tests/*.swift -o "$bin/Smoke"
codesign -s - --force --entitlements App/App.entitlements "$app"
# Set launch arguments on the isolated test process only. Never change system preferences.
for lang in en zh-Hans; do
    echo "Testing $lang"
    ORCA_TEST_LANGUAGE="$lang" "$bin/Smoke" -AppleLanguages "($lang)"
done
ORCA_TEST_LANGUAGE=en "$bin/Smoke" -AppleLanguages '(fr)' --localization-only
