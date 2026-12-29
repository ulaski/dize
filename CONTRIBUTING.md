# Contributing

Bug reports, fixes and translations are welcome. For a new feature, please open an issue first: Dize tries to stay small, and it's better to talk before you put work into something.

## Reporting a bug

Please include your macOS version, whether your screen has a notch, and what you did just before it happened. If Dize doesn't see Spotify, this shows what it is waiting for:

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "app.dize.Dize"'
```

## Working on the code

Open `Dize.xcodeproj` and press ⌘R. There are no dependencies to install. New files in `Dize/` and `DizeTests/` are picked up by themselves.

```bash
xcodebuild test -project Dize.xcodeproj -scheme Dize -destination 'platform=macOS' -testLanguage en
```

The tests never touch your Spotify, your collection or your settings, but a few panels flash on screen while they run. Put these in front of the command when you need them:

- `TEST_RUNNER_LIVE_LYRICS=1` also asks the real LRCLIB.
- `TEST_RUNNER_SNAPSHOT_DIR=/some/folder` saves pictures of every view. The pictures in the README come from here.

Please don't put real lyrics in code, tests or pictures; they are copyrighted. Make up a line instead.

## Where things are

| Folder | What's in it |
|---|---|
| `Dize/Player` | Talks to Spotify through Apple Events, and picks the album's colors |
| `Dize/Lyrics` | Finds, reads and caches lyrics |
| `Dize/Peek` | The shortcut, the free panel, the notch and the lines that come back |
| `Dize/Collection` | Saved lines, the collection window and the Markdown export |
| `design/icon.swift` | Draws the app icon and the menu bar icon |

## Translations

Text lives in `Dize/Localizable.xcstrings`, and the Spotify permission prompt in `Dize/InfoPlist.xcstrings`. Open them in Xcode and add your language.

## License

Dize is licensed under the GPL, version 3 or later. By contributing you agree that your work is shared under the same license.
