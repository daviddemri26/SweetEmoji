# Developing SweetEmoji

Open `Package.swift` in Xcode 26 or later, or use the macOS SDK from the command line. The Swift package has no third-party runtime dependencies.

## Build and test

```sh
xcrun --sdk macosx swift test
./Tools/build.sh
```

The build script generates the sticker icon, bundles the offline catalog, signs the app, verifies the signature and writes `.build/SweetEmoji.zip` for the current Mac architecture.

The default signature is ad hoc. If you have an Apple Development certificate, use the same signing identity and bundle identifier for each update to help preserve macOS permissions.

```sh
CODE_SIGN_IDENTITY="Apple Development" ./Tools/build.sh
```

Quit SweetEmoji before replacing it in Applications. On first launch from `/Applications/SweetEmoji.app`, SweetEmoji enables **Launch at Login**.

## Package a public release

Set `CODE_SIGN_IDENTITY` to your Developer ID Application identity and `NOTARY_PROFILE` to the name of an existing notarytool Keychain profile. Run `./Tools/build.sh --dmg` with a network connection.

This builds both architectures, strips debug symbols, signs the app with the hardened runtime and packages it with a link to Applications. The script submits the signed disk image to Apple, staples the ticket and verifies the result. Upload the versioned DMG and its SHA-256 file from `.build/` to the matching GitHub release.

## Check insertion

Place the cursor between two letters in a local document. Open the picker, type `coeur` and press Return. Confirm that one heart appears between the letters. Repeat with a mouse click in a browser text field. Check scrolling, Escape and the shortcut after login.

Secure input and switching apps can prevent insertion. Some editors ignore Unicode events. SweetEmoji never retries a posted event automatically. To copy deliberately, use Command-C with no search text selected.

## Refresh the screenshot

Run the build script first so the test can load the sticker artwork. The test captures the native AppKit palette in dark mode with 20 sample recents stored in isolated preferences.

```sh
SWEETEMOJI_RENDER_TEST="$PWD/.build/sweetemoji" xcrun --sdk macosx swift test
cp .build/sweetemoji.png docs/sweetemoji.png
```

The copy-only preview is saved separately as `.build/sweetemoji-copy.png`.

## Update the catalog

The app uses [Unicode Emoji 18.0 and CLDR 49](../Resources/Unicode-LICENSE.txt) and checks which sequences Apple Color Emoji supports at startup. To rebuild the catalog from the pinned sources, run `python3 Tools/generate_catalog.py` with Python 3.9 or later and a network connection.
