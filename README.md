<div align="center">

<img src="docs/icon.png" alt="Dize logo: a handwritten wave that ends in a yellow underline" width="160">

# Dize

**Lyrics for Spotify, in your Mac's notch.**

Hold a key to read along. Press K to underline a line you love.

[![Tests](https://github.com/ulaski/dize/actions/workflows/test.yml/badge.svg)](https://github.com/ulaski/dize/actions/workflows/test.yml)
[![License: GPL v3 or later](https://img.shields.io/badge/license-GPLv3%2B-blue.svg)](LICENSE)
[![macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-0b1640.svg)](#building)

</div>

<p align="center">
  <img src="docs/notch.gif" width="720" alt="Lyrics opening in the notch, a line being underlined, and the notch growing to show more lines">
  <br><sub>The songs in the pictures are made up.</sub>
</p>

> [!NOTE]
> This is an early version and there is no download yet. You [build it yourself](#building) with Xcode, which is free. If you'd rather wait, choose Watch › Custom › Releases at the top of this page and GitHub will tell you when there is one.

### Why "Dize"?

*Dize* is Turkish for a line of verse. The app shows you each one as it's sung and keeps the ones you underline. *(Pronounced dee-ZEH.)*

## What it does

- Shows the lyrics while you hold a key, or keeps them on screen if you tap it
- Puts them in the notch, or in a small panel you can drag anywhere. On a screen without a notch, the same shape hangs from the top edge.
- Collects the lines you underline in a window of their own, with the song and your notes. Click a line to play the song from there.
- Tells you when a line you once underlined comes up on another day: "You underlined this 3 months ago."
- Sits in the menu bar, without a Dock icon

<p align="center">
  <img src="docs/collection.png" width="720" alt="The collection window with underlined lines from several songs">
</p>

## Building

You need:

- macOS 15.6 or later. The app itself runs on macOS 15.0 and up.
- Xcode 26 or later. The newest one needs macOS 26.6. On an older system, get Xcode 26.3 from [Apple's downloads page](https://developer.apple.com/download/all/), where you sign in with a free Apple Account.
- The Spotify desktop app.

```bash
git clone https://github.com/ulaski/dize.git
cd dize
xcodebuild -project Dize.xcodeproj -scheme Dize -configuration Release -derivedDataPath build/DerivedData build
cp -R build/DerivedData/Build/Products/Release/Dize.app /Applications/
open /Applications/Dize.app
```

You don't need an Apple developer account. Once Spotify is open, macOS asks whether Dize may control it. Say yes, or Dize can't see what is playing.

To update, quit Dize, delete it from Applications, run `git pull` and repeat the last three commands. macOS may ask about Spotify again, because the app is signed on your own Mac.

To remove Dize, delete the app and the folders listed under [Privacy](#privacy), and run `defaults delete app.dize.Dize` to clear its settings.

## Usage

Click Dize's icon in the menu bar for its menu, which is also where you quit. Opening the app shows your collection. Until you underline your first line, it shows the keys instead.

| Key | What it does |
|---|---|
| Hold **⌃⌥L** (Control-Option-L) | Shows the lyrics, hides them when you let go |
| Tap **⌃⌥L** | Keeps the lyrics on screen, tap again to close them |
| **J** while holding, **⌃⌥J** while they stay on screen | Selects the previous line. After 4 seconds the selection follows the song again. |
| **K** while holding, **⌃⌥K** while they stay on screen | Underlines the selected line, press again to undo |

If ⌃⌥L doesn't suit you, choose "Change Shortcut…" in the menu. J and K then use the new shortcut's modifiers.

- Lines next to each other that you underline in one listen are kept as one passage.
- If you underline an old line again on another listen, its count goes up instead of adding a copy.
- An old line comes back at most once a day. You can turn this off in the menu.
- Click a line in the collection to play the song from there. Right-click it to add a note, copy or delete. The whole collection can be exported as Markdown.
- To start Dize with your Mac, turn on "Open at Login" in the menu.

### Where the lyrics live

At first they float. A tap opens a small panel that you can drag anywhere, and it remembers its place. Holding the key shows a bigger one in the middle of the screen.

To move them into the notch, drag the small panel onto it or choose "Show Lyrics in the Notch" in the menu. A tap then shows a single line under the notch, and holding the key makes the notch grow. The lyrics fade under the mouse and let clicks through to whatever is below. Click the notch to close them, or pull it down to take them out again.

## Privacy

- Your collection stays on your Mac, in `~/Library/Application Support/Dize`. There is no account and no tracking.
- To find lyrics, Dize sends the title, artist, album and duration of each song you play to [LRCLIB](https://lrclib.net), even while the lyrics are hidden. Songs whose lyrics it already has are not sent again.
- Cover images come from Spotify's servers. Dize contacts nobody else.
- Lyrics are cached in `~/Library/Caches/Dize`, and macOS keeps downloads in `~/Library/Caches/app.dize.Dize`. Both show which songs you played, and you can delete them at any time.
- The only privacy permission Dize asks for is to control Spotify. It doesn't use Accessibility, Input Monitoring or Screen Recording. It is not sandboxed.

## Good to know

- Lyrics come from LRCLIB, a community database, so some songs are missing or slightly off. Dize ships no lyrics of its own. They belong to their rights holders.
- Dize is free software. Spotify is not, and Dize does nothing without it. LRCLIB's server is [open source](https://github.com/tranxuanthang/lrclib). Dize is not affiliated with either. Spotify is a trademark of Spotify AB.
- macOS has no public way to keep the notch still while you swipe between desktops, so Dize uses a few private functions for that. If Apple removes them, the notch will vanish for a moment during swipes and the rest should keep working. See [`NotchSpace.swift`](Dize/Peek/NotchSpace.swift).

## Contributing

Report problems and ideas in the [issues](https://github.com/ulaski/dize/issues). To fix something or add a language, see [CONTRIBUTING.md](CONTRIBUTING.md). Dize speaks English and Turkish so far.

## License

Copyright © 2026 Ulaş Kılıçaslan

Dize is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.

Dize is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the [license](LICENSE) for details.
