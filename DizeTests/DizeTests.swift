import AppKit
import Carbon
import SwiftData
import SwiftUI
import Testing
@testable import Dize

private let song = Track(uri: "spotify:track:abc", title: "Deneme", artist: "Biri", album: "Albüm", duration: 200)
private let lrc = """
[ar:Biri]
[00:10.00] Birinci satır
[00:15.50] İkinci satır
[00:20.00]
[00:25.00] Üçüncü satır
[00:30.00] ikinci satır!
"""

struct LyricsTests {
    let lyrics = SyncedLyrics(lrc: lrc)!

    @Test func parsesTimesAndBlankLines() {
        #expect(lyrics.lines.map(\.time) == [10, 15.5, 20, 25, 30])
        #expect(lyrics.lines[2].isBlank)
    }

    @Test func parsesRepeatedStampsWordTagsAndOffset() {
        let parsed = SyncedLyrics(lrc: "[offset:500]\n[01:00.50][00:10]<00:10.00>Bir <00:10.50>iki")!
        #expect(parsed.lines == [LyricLine(time: 9.5, text: "Bir iki"), LyricLine(time: 60, text: "Bir iki")])
    }

    @Test func rejectsPlainText() {
        #expect(SyncedLyrics(lrc: "Zamansız söz\nİkinci satır") == nil)
        #expect(SyncedLyrics(lrc: "[00:01.00]\n[00:02.00] ") == nil)
    }

    @Test func findsCurrentLine() {
        #expect(lyrics.index(at: 9.9) == nil)
        #expect(lyrics.index(at: 10) == 0)
        #expect(lyrics.index(at: 15.4) == 0)
        #expect(lyrics.index(at: 500) == 4)
    }

    @Test func targetForgivesLatePress() {
        #expect(lyrics.targetIndex(at: 16) == 0)    // The second line has just started: the first one is meant.
        #expect(lyrics.targetIndex(at: 17) == 1)
        #expect(lyrics.targetIndex(at: 23) == 1)    // In a gap, the last line with text.
        #expect(lyrics.targetIndex(at: 10.2) == 0)  // Nothing before it.
        #expect(lyrics.targetIndex(at: 5) == nil)
    }
}

struct LyricsServiceTests {
    private func record(_ duration: Double?, synced: String? = lrc, instrumental: Bool = false) -> LyricsService.Record {
        .init(duration: duration, instrumental: instrumental, syncedLyrics: synced)
    }

    @Test func picksClosestDurationAndRejectsOtherVersions() {
        let records = [record(263), record(202), record(200.4), record(200, synced: nil), record(nil)]
        #expect(LyricsService.bestMatch(in: records, duration: 200)?.duration == 200.4)
        #expect(LyricsService.bestMatch(in: [record(263)], duration: 200) == nil)
    }

    @Test(arguments: [
        ("Şarkı - 2011 Remaster", "Şarkı"), ("Şarkı (feat. Biri)", "Şarkı"),
        ("Şarkı - Radio Edit", "Şarkı"), ("Gel-Git", "Gel-Git"), ("Olivia", "Olivia"), ("Bir - İki", "Bir - İki"),
    ])
    func simplifiesTitles(title: String, expected: String) {
        #expect(LyricsService.simplifiedTitle(title) == expected)
    }
}

private let monthAgo = Calendar.current.date(byAdding: .month, value: -3, to: .now)!

@MainActor
struct UnderlineTests {
    let store = try! LineStore(inMemory: true)
    let lyrics = SyncedLyrics(lrc: lrc)!

    private var saved: [SavedLine] { store.passages(trackURI: song.uri).sorted { $0.time < $1.time } }
    private func listen() -> Underlines { Underlines(store: store, track: song) }

    @Test func keepsContext() throws {
        #expect(try listen().toggle(1, in: lyrics) == .underlined(lines: 1))
        #expect(saved.map(\.text) == ["İkinci satır"])
        #expect((saved[0].previousText, saved[0].nextText, saved[0].time) == ("Birinci satır", "Üçüncü satır", 15.5))
    }

    @Test func secondPressUndoes() throws {
        let marks = listen()
        _ = try marks.toggle(1, in: lyrics)
        #expect(try marks.toggle(1, in: lyrics) == .undone)
        #expect(saved.isEmpty && marks.savedKeys.isEmpty)
    }

    @Test func neighboursBecomeOnePassageAcrossBlankLines() throws {
        let marks = listen()
        _ = try marks.toggle(3, in: lyrics)
        #expect(try marks.toggle(1, in: lyrics) == .underlined(lines: 2))  // A blank line in between does not split them.
        #expect(try marks.toggle(0, in: lyrics) == .underlined(lines: 3))
        #expect(saved.map(\.lines) == [["Birinci satır", "İkinci satır", "Üçüncü satır"]])
        #expect(saved[0].time == 10 && saved[0].previousText.isEmpty)
    }

    @Test func middleLineJoinsAndSplits() throws {
        let marks = listen()
        _ = try marks.toggle(0, in: lyrics)
        saved[0].note = "Not"
        _ = try marks.toggle(3, in: lyrics)
        #expect(saved.count == 2)
        #expect(try marks.toggle(1, in: lyrics) == .underlined(lines: 3))
        #expect(saved.count == 1 && saved[0].note == "Not")
        #expect(try marks.toggle(1, in: lyrics) == .undone)
        #expect(saved.map(\.text) == ["Birinci satır", "Üçüncü satır"])
    }

    @Test func laterListeningCountsInsteadOfUndoing() throws {
        _ = try listen().toggle(1, in: lyrics, date: monthAgo)
        let marks = listen()
        #expect(try marks.toggle(4, in: lyrics) == .repeated(count: 2))  // The chorus again, in lowercase.
        #expect(saved.count == 1 && saved[0].firstSavedAt == monthAgo && saved[0].lastSavedAt > monthAgo)
        #expect(try marks.toggle(4, in: lyrics) == .undone)
        #expect(saved[0].count == 1 && saved[0].lastSavedAt == monthAgo)
    }

    @Test func sameLineInAnyLanguage() {
        #expect(LineStore.key("I love it, I do") == LineStore.key("i love it I do!"))
        #expect(LineStore.key("IŞIKLAR İçinde") == LineStore.key("ışıklar içinde"))
        #expect(LineStore.key("I love it") != LineStore.key("I loved it"))
    }

    @Test func survivesDeletionFromCollection() throws {
        let marks = listen()
        _ = try marks.toggle(1, in: lyrics)
        store.delete(saved[0])
        try store.save()
        #expect(try marks.toggle(1, in: lyrics) == .underlined(lines: 1))
        #expect(saved.count == 1)
    }

    @Test func otherSongIsSeparate() throws {
        var other = song
        other.uri = "spotify:track:xyz"
        _ = try listen().toggle(0, in: lyrics)
        #expect(try Underlines(store: store, track: other).toggle(0, in: lyrics) == .underlined(lines: 1))
    }

    @Test func survivesReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        defer { for end in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + end) } }
        do {
            let container = try ModelContainer(for: SavedLine.self, configurations: ModelConfiguration(url: url))
            let line = SavedLine(track: song, date: .now)
            line.text = "Kalıcı"
            container.mainContext.insert(line)
            try container.mainContext.save()
        }
        let reopened = try ModelContainer(for: SavedLine.self, configurations: ModelConfiguration(url: url))
        #expect(try reopened.mainContext.fetch(FetchDescriptor<SavedLine>()).map(\.text) == ["Kalıcı"])
    }

    @Test func exportsMarkdown() throws {
        let marks = listen()
        _ = try marks.toggle(0, in: lyrics)
        _ = try marks.toggle(1, in: lyrics)
        saved[0].note = "Yağmurda"
        let text = MarkdownExport.text(for: saved)
        #expect(text.contains("## Deneme · Biri") && text.contains("> Birinci satır  \n> İkinci satır\n") && text.contains("0:10") && text.contains("Yağmurda"))
        #expect(MarkdownExport.timestamp(125) == "2:05")
    }
}

@MainActor
struct PeekModelTests {
    final class Clock { var now = Date.now }

    @Test func movesUnderlinesAndReleasesSelection() throws {
        let lyrics = SyncedLyrics(lrc: lrc)!, clock = Clock()
        let model = PeekModel(listening: .preview(track: song, lyrics: lyrics, status: .ready, position: 27),
                              store: try LineStore(inMemory: true), now: { clock.now })
        model.begin()
        #expect(model.currentIndex == 3 && model.selectedIndex == 3)
        model.toggleSelected()
        #expect(model.feedback == "Underlined" && model.selectedIsSaved)
        model.selectPrevious()
        #expect(model.selectedIndex == 1)  // Skips the blank line.
        model.toggleSelected()
        #expect(model.feedback == "2 lines underlined")
        model.toggleSelected()
        #expect(model.feedback == "Undone" && !model.isSaved(lyrics.lines[1]) && model.isSaved(lyrics.lines[3]))
        clock.now += PeekModel.selectionLifetime + 0.1
        model.tick()
        #expect(model.selectedIndex == 3 && model.feedback == nil)
    }

    @Test func windowFollowsSelection() throws {
        let model = PeekModel(listening: .preview(track: song, lyrics: SyncedLyrics(lrc: lrc), status: .ready, position: 31.5),
                              store: try LineStore(inMemory: true))
        model.begin()
        #expect(model.visibleRange(count: 3, before: 1) == 3..<5)
        for _ in 0..<3 { model.selectPrevious() }
        #expect(model.selectedIndex == 0 && model.visibleRange(count: 3, before: 1) == 0..<3)
    }
}

@MainActor
struct EncounterTests {
    private func line(_ time: Double, _ savedAt: Date) -> SavedLine {
        let line = SavedLine(track: song, date: savedAt)
        (line.text, line.time) = ("Satır", time)
        return line
    }

    @Test func picksNextOldLineOncePerDay() {
        let passed = line(10, monthAgo), next = line(40, monthAgo), later = line(90, monthAgo), today = line(30, .now)
        let all = [later, today, next, passed]
        #expect(EncounterController.next(in: all, position: 20, now: .now) { _ in nil } === next)
        #expect(EncounterController.next(in: all, position: 20, now: .now) { $0 === next ? .now : nil } === later)
        #expect(EncounterController.next(in: all, position: 20, now: .now) { $0 === next ? monthAgo : nil } === next)
        #expect(EncounterController.next(in: [today], position: 0, now: .now) { _ in nil } == nil)
    }

    @Test func speaksNaturally() {
        let calendar = Calendar.current
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
        let lastNight = calendar.date(byAdding: .hour, value: -13, to: noon)!
        #expect(EncounterController.message(savedAt: lastNight, now: noon) == "You underlined this yesterday")
        #expect(EncounterController.message(savedAt: calendar.date(byAdding: .month, value: -3, to: noon)!, now: noon) == "You underlined this 3 months ago")
    }
}

/// English is the main language, Turkish the second. Tests run with `-testLanguage en`.
struct LanguageTests {
    @Test func englishIsTheMainLanguage() throws {
        #expect(Bundle.main.developmentLocalization == "en")
        #expect(Set(Bundle.main.localizations).subtracting(["Base"]) == ["en", "tr"])
        #expect(Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: ["de-DE"]).first == "en")
        let turkish = try #require(Bundle.main.path(forResource: "tr", ofType: "lproj").flatMap(Bundle.init(path:)))
        #expect(turkish.localizedString(forKey: "Open Collection", value: nil, table: nil) == "Koleksiyonu Aç")
    }
}

struct PaletteTests {
    /// Makes a flat cover with two colors, from left to right.
    static func cover(_ left: CGColor, _ right: CGColor) -> CGImage {
        let context = CGContext(data: nil, width: 90, height: 90, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [left, right] as CFArray, locations: [0.3, 0.7])!,
                                   start: .zero, end: CGPoint(x: 90, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        return context.makeImage()!
    }

    static func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    /// Even the dimmest line must not drop below 3:1 contrast on the brightest cover.
    @Test(arguments: [color(1, 1, 1), color(1, 0.95, 0.1), color(0.4, 1, 0.9), color(0, 0, 0)])
    func dimmestLineStaysReadable(color: CGColor) throws {
        let palette = try #require(ArtworkPalette(image: Self.cover(color, color)))
        for background in palette.colors {
            func encode(_ value: Double) -> Double { value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055 }
            func decode(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            let text = SIMD3(encode(background.x), encode(background.y), encode(background.z)) * 0.55 + 0.45
            let textLuminance = ArtworkPalette.luminance(SIMD3(decode(text.x), decode(text.y), decode(text.z)))
            #expect((textLuminance + 0.05) / (ArtworkPalette.luminance(background) + 0.05) >= 3)
        }
    }

    @Test func keepsColoursAndTheirPlaces() throws {
        let palette = try #require(ArtworkPalette(image: Self.cover(Self.color(0.1, 0.2, 0.9), Self.color(0.9, 0.2, 0.1))))
        #expect(palette.colors.count == 9)
        #expect(palette.colors[3].z > palette.colors[3].x && palette.colors[5].x > palette.colors[5].z)
    }

    @Test func rejectsBrokenImage() {
        #expect(ArtworkPalette(imageData: Data("resim değil".utf8)) == nil)
    }
}

/// Creates the shortcut event the system would send, instead of pressing real keys.
@MainActor
@Suite(.serialized)
struct HotKeyTests {
    private func send(_ kind: Int, id: UInt32) {
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), 0, 0, &event)
        var hotKeyID = EventHotKeyID(signature: SpotifyPlayer.code("Dize"), id: id)
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                          MemoryLayout<EventHotKeyID>.size, &hotKeyID)
        SendEventToEventTarget(event, GetEventDispatcherTarget())
    }

    private func makePeek(held: @escaping () -> Bool) throws -> PeekController {
        let listening = Listening.preview(track: song, lyrics: SyncedLyrics(lrc: lrc), status: .ready, position: 27)
        return PeekController(model: PeekModel(listening: listening, store: try LineStore(inMemory: true)), isStillHeld: held)
    }

    private let hold = Duration.seconds(PeekController.tapLimit + 0.1)

    @Test func holdShowsReleaseHides() async throws {
        let peek = try makePeek { true }
        let id = HotKey.nextID
        #expect(peek.start())
        defer { peek.stop() }
        #expect(!peek.panel.isVisible)
        send(kEventHotKeyPressed, id: id)
        #expect(peek.panel.isVisible && !peek.panel.isKeyWindow)
        send(kEventHotKeyPressed, id: id + 2)  // K
        #expect(peek.model.feedback == "Underlined")
        try await Task.sleep(for: hold)
        send(kEventHotKeyReleased, id: id)
        try await Task.sleep(for: .milliseconds(500))
        #expect(!peek.panel.isVisible && !peek.model.isPinned && !peek.isShowing)
    }

    @Test func hidesWhenReleaseIsMissed() async throws {
        let peek = try makePeek { false }
        let id = HotKey.nextID
        #expect(peek.start())
        defer { peek.stop() }
        send(kEventHotKeyPressed, id: id)
        #expect(peek.panel.isVisible)
        try await Task.sleep(for: .seconds(1.2))
        #expect(!peek.panel.isVisible && !peek.model.isPinned)
    }

    @Test func tapPinsHoldPeeksTapCloses() async throws {
        let peek = try makePeek { true }
        let id = HotKey.nextID
        #expect(peek.start())
        defer { peek.stop() }
        send(kEventHotKeyPressed, id: id)
        send(kEventHotKeyReleased, id: id)
        try await Task.sleep(for: .milliseconds(400))
        #expect(peek.model.isPinned && peek.pinnedPanel.isVisible && !peek.panel.isVisible)
        send(kEventHotKeyPressed, id: id + 2)  // K also works while the lyrics are in the corner.
        #expect(peek.model.feedback == "Underlined")

        send(kEventHotKeyPressed, id: id)
        #expect(!peek.panel.isVisible)  // If the press is meant to close, the big panel must not flash.
        try await Task.sleep(for: hold + .milliseconds(100))
        #expect(peek.panel.isVisible)
        send(kEventHotKeyReleased, id: id)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!peek.panel.isVisible && peek.pinnedPanel.isVisible)

        send(kEventHotKeyPressed, id: id)
        send(kEventHotKeyReleased, id: id)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!peek.pinnedPanel.isVisible && !peek.isShowing)
    }
}

/// Writes the screens as PNG files when `SNAPSHOT_DIR` is set.
@MainActor
struct Snapshots {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
    func render() throws {
        let store = try LineStore(inMemory: true)
        let lyrics = SyncedLyrics(lrc: lrc)!
        let peek = PeekModel(listening: .preview(track: song, lyrics: lyrics, status: .ready, position: 27), store: store)
        peek.begin()
        try write(PeekView(model: peek).background(.indigo.gradient), "peek", 740, 440)
        peek.toggleSelected()
        peek.selectPrevious()
        peek.toggleSelected()
        try write(PeekView(model: peek).background(.indigo.gradient), "peek-saved", 740, 440)
        let covers = [
            ("dusk", PaletteTests.cover(PaletteTests.color(0.15, 0.28, 0.42), PaletteTests.color(0.92, 0.45, 0.4))),
            ("white", PaletteTests.cover(PaletteTests.color(1, 1, 1), PaletteTests.color(0.95, 0.95, 0.9))),
            ("yellow", PaletteTests.cover(PaletteTests.color(1, 0.85, 0.1), PaletteTests.color(0.9, 0.3, 0.5))),
        ]
        for (name, cover) in covers {
            let model = PeekModel(listening: .preview(track: song, lyrics: lyrics, status: .ready, position: 27, palette: ArtworkPalette(image: cover)), store: store)
            model.begin()
            try write(PeekView(model: model), "peek-\(name)", 740, 440)
            try write(PinnedView(model: model) {}, "pinned-\(name)", 440, 172)
            try write(EncounterView(lines: ["Birinci satır", "İkinci satır"], message: EncounterController.message(savedAt: monthAgo, now: .now), palette: ArtworkPalette(image: cover)), "encounter-\(name)", 440, 200)
        }
        let missing = PeekModel(listening: .preview(track: song, lyrics: nil, status: .noSyncedLyrics, position: 0), store: store)
        try write(PeekView(model: missing).background(.indigo.gradient), "peek-missing", 740, 440)

        try write(CollectionEmptyView(status: .needsPermission), "empty", 720, 520)
        store.passages(trackURI: song.uri).first?.note = "Gece yürürken takıldım buna."
        _ = try Underlines(store: store, track: Track(uri: "spotify:track:2", title: "Başka", artist: "Öteki", album: "", duration: 100)).toggle(0, in: lyrics)
        let collection = CollectionView(listening: peek.listening).modelContainer(store.container)
        try write(collection, "collection", 720, 420)
        try write(collection.environment(\.colorScheme, .dark), "collection-dark", 720, 420, dark: true)
    }

    /// Writes frame by frame how the stroke glides between lines when the selection changes.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
    func renderGlide() throws {
        let model = PeekModel(listening: .preview(track: song, lyrics: SyncedLyrics(lrc: lrc), status: .ready, position: 27), store: try LineStore(inMemory: true))
        model.begin()
        let host = NSHostingView(rootView: PeekView(model: model).background(Color.black))
        host.frame = NSRect(x: 0, y: 0, width: 740, height: 440)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: .now + 0.4)
        for frame in 0..<5 {
            if frame == 1 { model.selectPrevious() }
            if frame > 0 { RunLoop.main.run(until: .now + 0.08) }
            try save(host, "glide-\(frame)")
        }
    }

    private func write(_ view: some View, _ name: String, _ width: CGFloat, _ height: CGFloat, dark: Bool = false) throws {
        let host = NSHostingView(rootView: view.frame(width: width, height: height).background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + (name.hasPrefix("encounter") ? 1.3 : 0.6))
        try save(host, name)
    }

    private func save(_ host: NSView, _ name: String) throws {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let folder = URL(filePath: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]!)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: folder.appending(path: "\(name).png"))
    }
}

/// Asks the real LRCLIB when `LIVE_LYRICS=1` is set.
struct LiveLyricsTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_LYRICS"] != nil), arguments: [
        Track(uri: "spotify:track:1", title: "Senden Daha Güzel", artist: "Duman", album: "Seni Kendime Sakladım", duration: 249),
        Track(uri: "spotify:track:2", title: "Blinding Lights", artist: "The Weeknd", album: "After Hours", duration: 200),
        Track(uri: "spotify:track:3", title: "Gülümse - 2005 Remaster", artist: "Sezen Aksu", album: "Yok", duration: 302),
    ])
    func findsSyncedLyricsAndCaches(track: Track) async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let result = try await LyricsService(cacheDirectory: folder).lyrics(for: track)
        guard case .synced(let lyrics) = result else { Issue.record("Not found: \(track.title)"); return }
        #expect(lyrics.lines.count > 10 && lyrics.lines.last!.time < track.duration + 5)
        // Must come from disk without a network.
        let offline = URLSessionConfiguration.ephemeral
        offline.timeoutIntervalForRequest = 0.001
        #expect(try await LyricsService(session: URLSession(configuration: offline), cacheDirectory: folder).lyrics(for: track) == result)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_LYRICS"] != nil))
    func unknownSongIsUnavailable() async throws {
        let track = Track(uri: "spotify:track:4", title: "Qzxv Olmayan Şarkı 9931", artist: "Qzxv Kimse", album: "Yok", duration: 123)
        #expect(try await LyricsService(cacheDirectory: .temporaryDirectory.appending(path: UUID().uuidString)).lyrics(for: track) == .unavailable)
    }
}
