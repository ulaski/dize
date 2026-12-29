<img src="docs/icon.png" width="96" alt="">

# Dize

See the lyrics of the song playing in Spotify without switching to Spotify. Underline the lines you love, then replay the song from any of them.

![Lyrics opening in the notch, a line being underlined, and the notch growing to show more lines](docs/notch.gif)

*Dize* is Turkish for a line of verse.

## What it does

- **Nothing on screen until you ask.** Hold a key to peek at the lyrics, or tap it to keep them there.
- **Lives in the notch, or anywhere else.** Drag the lyrics to the notch and they become part of it. Drag them out and they float.
- **Remembers the lines you underline.** They collect in a window of their own, with the song, your notes and a way to play from that exact line.
- **Brings them back.** When a line you once underlined comes up on another day, Dize tells you: "You underlined this 3 months ago."

![The collection window with underlined lines from several songs](docs/collection.png)

## Requirements

- macOS 15 or later
- The Spotify desktop app, free or Premium
- Xcode 26 or later to build it

There is no ready-made download yet, so for now you build it yourself.

## Building

```bash
git clone https://github.com/ulaski/dize.git
cd dize
xcodebuild -project Dize.xcodeproj -scheme Dize -configuration Release -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Release/Dize.app
```

Or open `Dize.xcodeproj` in Xcode and press ⌘R. The first time, macOS asks whether Dize may control Spotify; without that it can't see what is playing. Because the app is signed locally, macOS may ask again after a rebuild.

## Usage

| Key | What it does |
|---|---|
| Hold **⌃⌥L** | Shows the lyrics, hides them when you let go |
| Tap **⌃⌥L** | Keeps the lyrics on screen, tap again to close them |
| **J** (⌃⌥J while they stay on screen) | Selects the previous line; after 4 seconds the selection follows the song again |
| **K** (⌃⌥K while they stay on screen) | Underlines the selected line, press again to undo |

If ⌃⌥L doesn't suit you, choose "Change Shortcut…" in the menu. J and K follow along with its modifiers.

- Lines you underline next to each other are kept as one passage.
- If you underline an old line again on another listen, its count goes up instead of adding a copy.
- A line comes back once a day at most, and you can turn that off in the menu.
- Click a line in the collection to play the song from there. Right-click it to add a note, copy or delete. The whole collection can be exported as Markdown.
- To start Dize with your Mac, move the app to the Applications folder, then turn on "Open at Login" in the menu.

### Where the lyrics live

The key decides how much you see; dragging decides where.

- **Free:** a small panel you can drag anywhere. It remembers its place. Holding the key shows the big panel in the middle of the screen.
- **In the notch:** drag the panel to the notch, or choose "Show Lyrics in the Notch" in the menu. A tap shows a single line under the notch, holding the key makes the notch grow. Pull the notch down to take the lyrics out again, or click it to close them.

In the notch, the lyrics fade under the mouse and let clicks through to whatever is below. Messages such as "Nothing is playing right now" go away after a few seconds; the lyrics come back with the next song. On screens without a notch, the same shape hangs from the top edge.

## Privacy

- Your collection stays on your Mac, in `~/Library/Application Support/Dize/Dize.store`. There is no account and no tracking.
- To find lyrics, the title, artist, album and duration of every song that plays are sent to [LRCLIB](https://lrclib.net). Lyrics it finds are cached in `~/Library/Caches/Dize/Lyrics`.
- Cover images are downloaded from Spotify's servers. Nothing is sent anywhere else.

## Good to know

- **Lyrics** come from LRCLIB, a community database, so some songs are missing or slightly off. Dize ships no lyrics of its own; they belong to their rights holders.
- **A private macOS function** keeps the notch still while you swipe between desktops, because macOS offers no public one. If a future version removes it, the notch will vanish for a moment during swipes and everything else will keep working. It also means this version couldn't be on the App Store. See [`NotchSpace.swift`](Dize/Peek/NotchSpace.swift).
- **Dize is not affiliated with Spotify or LRCLIB.** Spotify is a trademark of Spotify AB.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Dize speaks English and Turkish; more languages are welcome.

## License

Copyright © 2026 Ulaş Kılıçaslan

Dize is free software: you can redistribute it and modify it under the terms of the [GNU General Public License](LICENSE), version 3 or, at your option, any later version. It comes without any warranty.
