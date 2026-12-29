# Dize

See the lyrics of the song playing in Spotify without switching to Spotify. Underline the lines you love, then replay the song from any of them.

## Usage

| Key | What it does |
|---|---|
| Hold **⌃⌥L** | Shows the lyrics, hides them when you let go |
| Tap **⌃⌥L** | Keeps the lyrics on screen, tap again to close them |
| **J** (⌃⌥J while they stay on screen) | Selects the previous line; after 4 seconds the selection follows the song again |
| **K** (⌃⌥K while they stay on screen) | Underlines the selected line, press again to undo |

- Lines you underline next to each other are kept as one passage.
- If you underline an old line again on another listen, its count goes up instead of adding a copy.
- When a line you underlined comes up in a song on another day, it appears briefly at the bottom of the screen. Once a day at most; you can turn it off in the menu.

### Where the lyrics live

The key decides how much you see; dragging decides where.

- **Free:** a small panel you can drag anywhere. It remembers its place. Holding the key shows the big panel in the middle of the screen.
- **In the notch:** drag the panel to the notch, or choose "Show Lyrics in the Notch" in the menu. A tap shows a single line under the notch, holding the key makes the notch grow. Pull the notch down to take the lyrics out again, or click it to close them.

In the notch, the lyrics fade under the mouse and let clicks through to whatever is below. Messages such as "Nothing is playing right now" go away after a few seconds; the lyrics come back with the next song. On screens without a notch, the same shape hangs from the top edge.

Everything you underline lives in the collection window. Click a line and Spotify plays the song from there. Right-click to add a note, copy or delete.

"Open at Login" is in the menu. Move the app to the Applications folder before turning it on.

## Building

Open `Dize.xcodeproj` in Xcode and press ⌘R, or:

```bash
xcodebuild -project Dize.xcodeproj -scheme Dize -configuration Release -derivedDataPath build/DerivedData build
```

The app is signed locally, so macOS may ask for the Spotify permission again after a rebuild.

Tests: `xcodebuild test -project Dize.xcodeproj -scheme Dize -destination 'platform=macOS' -testLanguage en`

Prefix the command with `TEST_RUNNER_LIVE_LYRICS=1` to also try the real LRCLIB, or with `TEST_RUNNER_SNAPSHOT_DIR=/folder` to save screenshots.

## Languages

English is the main language and Turkish is the second. Translations are in `Dize/Localizable.xcstrings`; the text of the Spotify permission prompt is in `Dize/InfoPlist.xcstrings`.

## Data

- Collection: `~/Library/Application Support/Dize/Dize.store` (only on this Mac)
- Lyrics cache: `~/Library/Caches/Dize/Lyrics`
- To find lyrics, the title, artist, album and duration of every song that plays are sent to [LRCLIB](https://lrclib.net). Nothing is sent anywhere else; cover images are downloaded from Spotify's servers.
