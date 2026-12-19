#!/bin/bash
# Build locally with the Xcode selected by xcode-select.
set -euo pipefail
cd "$(dirname "$0")/.."
xcrun --sdk macosx swift build -c release
bin="$(xcrun --sdk macosx swift build -c release --show-bin-path)"
# Sign outside synced folders: Finder can add metadata to an .app while codesign is running.
stage="$(mktemp -d "${TMPDIR:-/tmp}/SweetEmoji-build.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/SweetEmoji.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/SweetEmoji" "$app/Contents/MacOS/SweetEmoji"
install -m 644 Resources/Info.plist "$app/Contents/"
install -m 644 Resources/catalog.json Resources/Unicode-LICENSE.txt "$app/Contents/Resources/"
xcrun --sdk macosx swift Tools/icon.swift .build/SweetEmoji.iconset
iconutil -c icns .build/SweetEmoji.iconset -o "$app/Contents/Resources/SweetEmoji.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign "${CODE_SIGN_IDENTITY:--}" --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --keepParent --norsrc "$app" "$stage/SweetEmoji.zip"
mv "$stage/SweetEmoji.zip" .build/SweetEmoji.zip
echo "$PWD/.build/SweetEmoji.zip"
