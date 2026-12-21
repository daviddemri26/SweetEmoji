#!/bin/bash
# Build locally with the Xcode selected by xcode-select.
set -euo pipefail
cd "$(dirname "$0")/.."
installed="/Applications/SweetEmoji.app"
mode="${1:-}"
scratch=.build
build=(-c release --disable-automatic-resolution)
sign=(--sign "${CODE_SIGN_IDENTITY:--}" --timestamp=none)
case "$mode" in
    "") ;;
    --local) ;;
    --restore) exec xcrun --sdk macosx swift Tools/switch-local.swift "$installed" ;;
    --dmg|--preview-dmg)
        scratch=.build/universal
        build+=(--arch arm64 --arch x86_64 --scratch-path "$scratch")
        if [[ "$mode" == --dmg ]]; then
            : "${CODE_SIGN_IDENTITY:?Set the Developer ID Application signing identity}"
            : "${NOTARY_PROFILE:?Set the notarytool Keychain profile name}"
            sign=(--sign "$CODE_SIGN_IDENTITY" --options runtime --timestamp)
        else
            : "${2:?Use Tools/publish.py for a preview with a disposable public key}"
            sign=(--sign - --timestamp=none)
        fi
        ;;
    *) echo "Usage: ./Tools/build.sh [--local|--restore|--dmg]" >&2; exit 2 ;;
esac
xcrun --sdk macosx swift build "${build[@]}"
bin="$(xcrun --sdk macosx swift build "${build[@]}" --show-bin-path)"
# Sign outside synced folders: Finder can add metadata to an .app while codesign is running.
stage="$(mktemp -d "${TMPDIR:-/tmp}/SweetEmoji-build.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/image/SweetEmoji.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
if [[ "$mode" == --local ]]; then
    # Reuse the installed development certificate. Never fall back to an ad hoc signature.
    codesign --verify --strict "$installed"
    codesign -d --extract-certificates="$stage/cert" "$installed"
    requirement="$(codesign -dr - "$installed" 2>&1 | sed -n 's/^designated => //p')"
    if [[ ! -s "$stage/cert0" || -z "$requirement" ]]; then
        echo "Local testing requires a signed installation in $installed." >&2
        exit 1
    fi
    identity="$(shasum -a 1 "$stage/cert0" | awk '{print toupper($1)}')"
    sign=(--sign "$identity" --timestamp=none)
fi
install -m 755 "$bin/SweetEmoji" "$app/Contents/MacOS/SweetEmoji"
if [[ "$mode" == --dmg || "$mode" == --preview-dmg ]]; then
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
if [[ "$mode" == --preview-dmg ]]; then
    plutil -replace SUPublicEDKey -string "$2" "$app/Contents/Info.plist"
elif [[ "$mode" != --dmg ]]; then
    # Development copies must never update themselves from the public feed.
    plutil -remove SUPublicEDKey "$app/Contents/Info.plist"
fi
if [[ "$mode" == --local || "$mode" == --preview-dmg ]]; then
    plutil -insert SweetEmojiLocalTest -bool YES "$app/Contents/Info.plist"
fi
install -m 644 Resources/catalog.json Resources/Unicode-LICENSE.txt "$app/Contents/Resources/"
install -m 644 "$scratch/artifacts/sparkle/Sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
framework="$app/Contents/Frameworks/Sparkle.framework"
ditto --norsrc --noextattr "$bin/Sparkle.framework" "$framework"
# SweetEmoji is not sandboxed. Omit unused XPC services and development headers.
for part in XPCServices Headers PrivateHeaders Modules; do
    rm -rf "$framework/$part" "$framework/Versions/Current/$part"
done
for component in "$framework/Versions/Current/Autoupdate" "$framework/Versions/Current/Updater.app" "$framework"; do
    codesign --force "${sign[@]}" "$component"
done
xcrun --sdk macosx swift Tools/icon.swift .build/SweetEmoji.iconset
iconutil -c icns .build/SweetEmoji.iconset -o "$app/Contents/Resources/SweetEmoji.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --force "${sign[@]}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
if [[ "$mode" == --local ]]; then
    codesign --verify --strict -R="$requirement" "$app"
    xcrun --sdk macosx swift Tools/switch-local.swift "$installed" "$app"
    exit 0
fi
if [[ "$mode" != --dmg && "$mode" != --preview-dmg ]]; then
    ditto -c -k --keepParent --norsrc "$app" "$stage/SweetEmoji.zip"
    mv "$stage/SweetEmoji.zip" .build/SweetEmoji.zip
    echo "$PWD/.build/SweetEmoji.zip"
    exit 0
fi

version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
name="SweetEmoji-$version.dmg"
ln -s /Applications "$stage/image/Applications"
hdiutil create -quiet -volname SweetEmoji -format UDZO -fs HFS+ -srcfolder "$stage/image" "$stage/$name"
if [[ "$mode" == --preview-dmg ]]; then
    mkdir -p .build/preview
    mv "$stage/$name" .build/preview/
    echo "$PWD/.build/preview/$name"
    exit 0
fi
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
