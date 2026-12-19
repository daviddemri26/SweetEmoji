# SweetEmoji

A native emoji picker for macOS 26 and later. Press **⌃E**, search in English or French, and hit **Return** to insert an emoji at the cursor. SweetEmoji works offline and keeps your 20 most recent emoji on your Mac.

<p align="center">
  <img src="docs/sweetemoji.png" width="464" alt="SweetEmoji in dark mode with two rows of recent emoji, a search field and category shortcuts">
</p>

## Getting started

With Xcode 26 or later selected, run the following command from the repository root.

```sh
./Tools/build.sh
```

Open `.build/SweetEmoji.zip`, move **SweetEmoji.app** to **Applications**, and launch it. The menu bar smile lets you change the shortcut or turn off **Launch at Login**.

## Using the picker

- Try `heart`, `cœur` or `coeur`. Click a result or use the arrow keys and **Return**.
- Choose **Enable Insertion…** to grant Accessibility access. Until then, selecting an emoji copies it. Direct insertion leaves your clipboard intact.
- Press **Escape** to close the picker. The default **Control-E** shortcut replaces the usual end-of-line command while SweetEmoji runs.

[Build, signing and tests](docs/Development.md) · [Unicode data license](Resources/Unicode-LICENSE.txt)
