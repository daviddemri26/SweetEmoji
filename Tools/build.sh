#!/bin/bash
# Build locally with the Xcode selected by xcode-select.
set -euo pipefail
cd "$(dirname "$0")/.."
build=(-c release)
sign=(--sign "${CODE_SIGN_IDENTITY:--}" --timestamp=none)
case "${1:-}" in
    "") ;;
    --dmg)
        : "${CODE_SIGN_IDENTITY:?Set the Developer ID Application signing identity}"
        : "${NOTARY_PROFILE:?Set the notarytool Keychain profile name}"
        build+=(--arch arm64 --arch x86_64 --scratch-path .build/universal)
        sign=(--sign "$CODE_SIGN_IDENTITY" --options runtime --timestamp)
        ;;
    *) echo "Usage: ./Tools/build.sh [--dmg]" >&2; exit 2 ;;
esac
xcrun --sdk macosx swift build "${build[@]}"
bin="$(xcrun --sdk macosx swift build "${build[@]}" --show-bin-path)"
# Sign outside synced folders: Finder can add metadata to an .app while codesign is running.
stage="$(mktemp -d "${TMPDIR:-/tmp}/SweetEmoji-build.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/image/SweetEmoji.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/SweetEmoji" "$app/Contents/MacOS/SweetEmoji"
if [[ "${1:-}" == --dmg ]]; then
    executable="$app/Contents/MacOS/SweetEmoji"
    xcrun strip -S "$executable"
    case "$(xcrun lipo -archs "$executable")" in
        "arm64 x86_64"|"x86_64 arm64") ;;
        *) echo "Expected both Apple silicon and Intel builds" >&2; exit 1 ;;
    esac
    if LC_ALL=C grep -aEq '/Users/|/var/folders/' "$executable"; then
        echo "Unexpected local path in the release binary" >&2
        exit 1
    fi
fi
install -m 644 Resources/Info.plist "$app/Contents/"
install -m 644 Resources/catalog.json Resources/Unicode-LICENSE.txt "$app/Contents/Resources/"
xcrun --sdk macosx swift Tools/icon.swift .build/SweetEmoji.iconset
iconutil -c icns .build/SweetEmoji.iconset -o "$app/Contents/Resources/SweetEmoji.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --force "${sign[@]}" "$app"
codesign --verify --strict --verbose=2 "$app"
if [[ "${1:-}" != --dmg ]]; then
    ditto -c -k --keepParent --norsrc "$app" "$stage/SweetEmoji.zip"
    mv "$stage/SweetEmoji.zip" .build/SweetEmoji.zip
    echo "$PWD/.build/SweetEmoji.zip"
    exit 0
fi

version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
name="SweetEmoji-$version.dmg"
ln -s /Applications "$stage/image/Applications"
hdiutil create -quiet -volname SweetEmoji -format UDZO -fs HFS+ -srcfolder "$stage/image" "$stage/$name"
codesign --sign "$CODE_SIGN_IDENTITY" --timestamp "$stage/$name"
xcrun notarytool submit "$stage/$name" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$stage/$name"
xcrun stapler validate "$stage/$name"
codesign --verify --strict "$stage/$name"
hdiutil verify -quiet "$stage/$name"
spctl --assess --type open --context context:primary-signature --verbose=2 "$stage/$name"
mv "$stage/$name" .build/
(cd .build && shasum -a 256 "$name" > "$name.sha256")
echo "$PWD/.build/$name"
