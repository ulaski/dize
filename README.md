<div align="center">

<img src="docs/icon.png" alt="Dize logo: a handwritten wave that ends in a yellow underline" width="160">

# Dize

**Lyrics for Spotify, in your Mac's notch.**

Follow the song without leaving what you're doing, underline the lines you love,<br>and play them again whenever you like.

[![Tests](https://github.com/ulaski/dize/actions/workflows/test.yml/badge.svg)](https://github.com/ulaski/dize/actions/workflows/test.yml)
[![License: GPL v3 or later](https://img.shields.io/badge/license-GPLv3%2B-blue.svg)](LICENSE)
[![macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-0b1640.svg)](#building)

</div>

<p align="center">
  <img src="docs/notch.gif" width="720" alt="Lyrics opening in the notch, a line being underlined, and the notch growing to show more lines">
  <br><sub>The songs in the pictures are made up.</sub>
</p>

> [!NOTE]
> This is an early version without a ready-made download: you [build it yourself](#building) with Xcode, which is free. To hear when there is a download, choose Watch › Custom › Releases at the top of this page.

### Why "Dize"?

*Dize* is Turkish for a single line of verse, and that is what the app is about: the one line being sung right now, and the ones worth keeping. *(Pronounced dee-ZEH.)*

## What it does

- **Stays out of the way.** Hold a key to peek at the lyrics, or tap it to keep them on screen. It's a small menu bar app without a Dock icon.
- **Lives in the notch, or anywhere else.** Drag the lyrics to the notch and they become part of it. Drag them out and they float. No notch? The same shape hangs from the top edge of the screen.
- **Remembers the lines you underline.** They collect in a window of their own, with the song, your notes and a way to play from that exact line.
- **Brings them back.** When a line you once underlined comes up on another day, Dize tells you: "You underlined this 3 months ago."

<p align="center">
  <img src="docs/collection.png" width="720" alt="The collection window with underlined lines from several songs">
</p>

## Building

You need:

- macOS 15.6 or later. The app itself runs on macOS 15.0 and up.
- Xcode 26 or later. The newest one asks for macOS 26.6; on an older system, get Xcode 26.3 from [Apple's downloads page](https://developer.apple.com/download/all/), which asks you to sign in with a free Apple Account.
- The Spotify desktop app.

```bash
git clone https://github.com/ulaski/dize.git
cd dize
xcodebuild -project Dize.xcodeproj -scheme Dize -configuration Release -derivedDataPath build/DerivedData build
cp -R build/DerivedData/Build/Products/Release/Dize.app /Applications/
open /Applications/Dize.app
```

You don't need an Apple developer account. Once Spotify is open, macOS asks whether Dize may control it; without that it can't see what is playing.

**To update,** quit Dize, delete it from Applications, run `git pull` and repeat the last three commands. macOS may ask about Spotify again, because the app is signed on your own Mac. **To remove it,** delete the app and the folders listed under [Privacy](#privacy), and run `defaults delete app.dize.Dize` to clear its settings.

## Usage

Dize's menu, including Quit, is behind its icon in the menu bar. Opening the app shows your collection, and until you underline your first line, the keys.

| Key | What it does |
|---|---|
| Hold **⌃⌥L** (Control-Option-L) | Shows the lyrics, hides them when you let go |
| Tap **⌃⌥L** | Keeps the lyrics on screen, tap again to close them |
| **J** while holding, **⌃⌥J** while they stay on screen | Selects the previous line; after 4 seconds the selection follows the song again |
| **K** while holding, **⌃⌥K** while they stay on screen | Underlines the selected line, press again to undo |

If ⌃⌥L doesn't suit you, choose "Change Shortcut…" in the menu. J and K follow along with its modifiers.

- Lines next to each other that you underline in one listen are kept as one passage.
- If you underline an old line again on another listen, its count goes up instead of adding a copy.
- An old line comes back at most once a day. You can turn this off in the menu.
- Click a line in the collection to play the song from there. Right-click it to add a note, copy or delete. The whole collection can be exported as Markdown.
- To start Dize with your Mac, turn on "Open at Login" in the menu.

### Where the lyrics live

The key decides how much you see; dragging decides where.

- **Free:** a small panel you can drag anywhere. It remembers its place. Holding the key shows the big panel in the middle of the screen.
- **In the notch:** drag the panel to the notch, or choose "Show Lyrics in the Notch" in the menu. A tap shows a single line under the notch, holding the key makes the notch grow. Pull the notch down to take the lyrics out again, or click it to close them.

In the notch, the lyrics fade under the mouse and let clicks through to whatever is below.

## Privacy

- Your collection stays on your Mac, in `~/Library/Application Support/Dize`. There is no account and no tracking.
- To find lyrics, Dize sends the title, artist, album and duration of each song you play to [LRCLIB](https://lrclib.net), even while the lyrics are hidden. Songs whose lyrics it already has are not sent again.
- Cover images come from Spotify's servers. Dize contacts nobody else.
- Lyrics are cached in `~/Library/Caches/Dize`, and macOS keeps downloads in `~/Library/Caches/app.dize.Dize`. Both show which songs you played, and you can delete them at any time.
- The only privacy permission Dize asks for is to control Spotify. It doesn't use Accessibility, Input Monitoring or Screen Recording. It is not sandboxed.

## Good to know

- **Lyrics** come from LRCLIB, a community database, so some songs are missing or slightly off. Dize ships no lyrics of its own; they belong to their rights holders.
- **Dize is free software, but Spotify is not,** and Dize does nothing without it. LRCLIB's server is [open source](https://github.com/tranxuanthang/lrclib). Dize is not affiliated with either. Spotify is a trademark of Spotify AB.
- **A few private macOS functions** keep the notch still while you swipe between desktops, because macOS offers no public way. If Apple removes them, the notch will vanish for a moment during swipes and the rest should keep working. See [`NotchSpace.swift`](Dize/Peek/NotchSpace.swift).

## Contributing

Something wrong, or an idea? [Open an issue](https://github.com/ulaski/dize/issues). To fix something or add a language, see [CONTRIBUTING.md](CONTRIBUTING.md). Dize speaks English and Turkish so far.

## License

Copyright © 2026 Ulaş Kılıçaslan

Dize is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.

Dize is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the [license](LICENSE) for details.
