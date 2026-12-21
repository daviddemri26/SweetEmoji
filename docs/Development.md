# Developing SweetEmoji

Open `Package.swift` in Xcode 26 or later, or use the macOS SDK from the command line. SwiftPM downloads the pinned [Sparkle](https://sparkle-project.org/) framework on the first build. Commit `Package.resolved` when updating the dependency.

## Build and test

```sh
xcrun --sdk macosx swift test
python3 -m unittest discover -s Tests
./Tools/build.sh
```

The build script generates the icon, bundles the offline catalog, embeds Sparkle and its license, signs the nested helpers before the app and verifies the bundle. The default build writes `.build/SweetEmoji.zip` for the current Mac architecture. Only public DMG builds start Sparkle. Local previews and development ZIPs leave the installed copy's update settings alone.

The default signature is ad hoc. If you have an Apple Development certificate, use the same signing identity and bundle identifier for each update to help preserve macOS permissions.

```sh
CODE_SIGN_IDENTITY="Apple Development" ./Tools/build.sh
```

Quit SweetEmoji before replacing it in Applications. On first launch from `/Applications/SweetEmoji.app`, SweetEmoji enables **Launch at Login**.

## Try a local build

Run `./Tools/build.sh --local` to build and start a preview. This requires a signed copy in `/Applications/SweetEmoji.app` and its matching signing identity in your keychain. The script signs the preview and checks the installed app's designated requirement before quitting either copy. It reuses `~/Library/Caches/com.daviddemri.SweetEmoji/SweetEmoji.app` on each run. The installed app stays intact.

- Use the menu bar smile or your shortcut to toggle the picker. Right-click or Control-click and choose **Settings…** to change the shortcut. Login and update controls are disabled in this preview. The tooltip identifies the local build.
- The preview reads your current shortcut and recent emoji. Changes last for that session only. The login item stays with the installed app.
- Run `./Tools/build.sh --restore` to switch back and remove the cached preview. Use this command before launching the installed app to avoid a shortcut conflict.

## Publish an update

1. Increase both `CFBundleShortVersionString` (x.y.z) and `CFBundleVersion` (integer) in `Resources/Info.plist`. Update [ReleaseNotes.md](../ReleaseNotes.md) with the matching heading and changes. The same notes appear in Sparkle and on GitHub.
2. Run `./Tools/publish.py` with Python 3.9 or later to rehearse locally. This runs the Swift and release tests, builds an ad hoc universal DMG and verifies the generated appcast and DMG signatures with a disposable key. Output stays in `.build/preview/`. The rehearsal skips notarization, production signing keys and uploads.
3. Commit and push the release source to `main`. On the signing Mac, authenticate GitHub CLI, set `CODE_SIGN_IDENTITY` to the Developer ID Application identity and `NOTARY_PROFILE` to an existing notarytool Keychain profile. Run the following from a clean checkout when ready to publish publicly.

```sh
./Tools/publish.py --publish
```

The script checks the GitHub release and source revision, runs tests, checks the Sparkle public key, and calls `./Tools/build.sh --dmg`. That command alone only packages the app. It builds for Apple silicon and Intel, signs with the hardened runtime, notarizes the DMG with Apple, staples the ticket and verifies Gatekeeper.

Sparkle signs the final DMG and the single-version feed. The script checks the signatures, version, bundle ID, release notes, URL and checksum before creating the GitHub release. It downloads both assets anonymously and compares the bytes before committing and pushing `docs/appcast.xml` and the two download links on `main`. GitHub Pages serves `/docs` at `https://daviddemri26.github.io/SweetEmoji/`. The script waits for the published feed and homepage to match the local files. Keep `.nojekyll` and the feed's Git attributes intact. Editing signed XML invalidates the signature.

If the upload succeeded but the public download checks failed, leave `.build/publish-vX.Y.Z/` intact and run `./Tools/publish.py --resume` from the same clean source commit. This verifies the existing assets and finishes Pages without creating a second release. If the Pages commit already exists locally, retry its push. If it has reached GitHub, check the Pages deployment and compare the live feed with `docs/appcast.xml` before announcing the update.

The Sparkle key for `com.daviddemri.SweetEmoji` lives in the signing Mac's login Keychain. Back it up securely outside the repository. Restore the same key on any replacement signing Mac. Only its public half belongs in `SUPublicEDKey`. Keep the bundle ID and Developer ID identity stable. See [Sparkle signing and key rotation](https://sparkle-project.org/documentation/#rotating-signing-keys).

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
