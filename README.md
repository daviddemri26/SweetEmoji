# SweetEmoji

[![DMG downloads across all releases](https://raw.githubusercontent.com/daviddemri26/SweetEmoji/codex/downloads/downloads.svg)](https://github.com/daviddemri26/SweetEmoji/releases)

A native emoji picker for macOS 26 and later. Press **⌃E**, search in English or French, and hit **Return** to insert an emoji at the cursor. SweetEmoji works offline and keeps your 20 most recent emoji on your Mac.

**[Download SweetEmoji for Mac](https://github.com/daviddemri26/SweetEmoji/releases/download/v1.1.0/SweetEmoji-1.1.0.dmg)** · [Website](https://daviddemri26.github.io/SweetEmoji/) · [Release notes](https://github.com/daviddemri26/SweetEmoji/releases/latest)

<p align="center">
  <img src="docs/sweetemoji.png" width="464" alt="SweetEmoji in dark mode with two rows of recent emoji, a search field and category shortcuts">
</p>

## Install

The universal download supports Apple silicon and Intel Macs running macOS 26 or later. It is signed with Developer ID and notarized by Apple.

1. Open the downloaded DMG and drag **SweetEmoji** to **Applications**.
2. Eject the disk image and launch SweetEmoji from Applications.
3. Press **Control-E** in a text field. In 1.1.0 and later, you can also click the smile in the menu bar to open or close the picker. Right-click or Control-click the smile and choose **Settings…** to change the shortcut or turn off **Launch at login**.

## Updates

Starting in 1.1.0, SweetEmoji uses [Sparkle](https://sparkle-project.org/) to check for updates once a day while running. Click the macOS notification to review an update. A red dot on the top right of the smile signals an update even if notifications are off. Right-click the smile, open **Settings…** and choose **View Update…**.

Automatic installation is off by default. Turn on **Install updates automatically** in Settings to install downloaded updates when SweetEmoji quits. Turning off **Check for updates automatically** also turns off automatic installation. **Check for Updates…** remains available. Searching and inserting emoji work offline.

If you have 1.0.0, quit SweetEmoji and replace the app in Applications manually once when upgrading to 1.1.0 or later.

## Using the picker

- Try `heart`, `cœur` or `coeur`. Click a result or use the arrow keys and **Return**.
- Turn on **Reduce Motion** in macOS Accessibility settings to skip the fades when opening the picker, switching categories or hovering over emoji.
- Choose **Enable Insertion…** to grant Accessibility access. Until then, selecting an emoji copies it. Direct insertion leaves your clipboard intact.
- Press **Escape** to close the picker. The default **Control-E** shortcut replaces the usual end-of-line command while SweetEmoji runs.

[Build, signing and tests](docs/Development.md) · [Unicode data license](Resources/Unicode-LICENSE.txt)
