// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon
import SwiftData
import SwiftUI
import Synchronization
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

    @Test func waitsWhenAskedTo() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BusyServer.self]
        let service = LyricsService(session: URLSession(configuration: configuration),
                                    cacheDirectory: .temporaryDirectory.appending(path: UUID().uuidString))
        for _ in 1...3 { await #expect(throws: URLError.self) { try await service.lyrics(for: song) } }
        #expect(BusyServer.requests.withLock(\.self) == 1)
        try await Task.sleep(for: .seconds(1.4))
        await #expect(throws: URLError.self) { try await service.lyrics(for: song) }
        #expect(BusyServer.requests.withLock(\.self) == 2)
    }
}

/// Always answers "too many requests, come back in a second".
private final class BusyServer: URLProtocol {
    static let requests = Mutex(0)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.requests.withLock { $0 += 1 }
        let answer = HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": "1"])!
        client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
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

    @Test func notchIsWideEnoughForTheSong() {
        func width(_ lines: [String]) -> CGFloat {
            NotchState.lineWidth(for: SyncedLyrics(lrc: lines.enumerated().map { "[00:\(10 + $0).00] \($1)" }.joined(separator: "\n"))!)
        }
        let short = Array(repeating: "short", count: 20), long = String(repeating: "word ", count: 14)
        #expect(width(short) == 320)
        #expect(width(short + [long]) > 320 && width(short + [long]) < width(Array(repeating: long, count: 5)))
        #expect(width([String(repeating: long, count: 4)]) == 560)
    }

    @Test func singleLineUnderlinesWhatItShows() throws {
        let clock = Clock()
        func make(_ position: Double) throws -> PeekModel {
            let model = PeekModel(listening: .preview(track: song, lyrics: SyncedLyrics(lrc: lrc), status: .ready, position: position),
                                  store: try LineStore(inMemory: true), now: { clock.now })
            model.begin()
            return model
        }
        let model = try make(16)
        #expect(model.selectedIndex == 0)  // Just started, so the big panel means the line before.
        model.isCompact = true
        #expect(model.selectedIndex == 1 && model.lineIndex == 1)
        model.selectPrevious()
        #expect(model.lineIndex == 0)
        model.toggleSelected()
        clock.now += PeekModel.compactLifetime + 0.1
        model.tick()
        #expect(model.lineIndex == 1)

        let gap = try make(23)
        gap.isCompact = true
        #expect(gap.lineIndex == 2 && gap.selectedIndex == 1)  // Shows ♪, underlines the last sung line.
        gap.toggleSelected()
        #expect(gap.lineIndex == 1 && gap.selectedIsSaved)
    }

    /// The lyrics of the next song can arrive before the model has caught up with it.
    @Test func shorterSongAfterALongOne() throws {
        let listening = Listening.preview(track: song, lyrics: SyncedLyrics(lrc: lrc), status: .ready, position: 31)
        let store = try LineStore(inMemory: true)
        let model = PeekModel(listening: listening, store: store)
        model.begin()
        model.selectPrevious()
        let next = Track(uri: "spotify:track:def", title: "Kısa", artist: "Biri", album: "Albüm", duration: 200)
        listening.previewNext(next, SyncedLyrics(lrc: "[00:01.00] Tek satır")!)
        #expect(model.visibleRange(count: 5, before: 3) == 0..<1)
        #expect(model.visibleRange(count: 3, before: 1) == 0..<1)
        model.selectPrevious()
        model.toggleSelected()
        #expect(store.passages(trackURI: song.uri).isEmpty && store.passages(trackURI: next.uri).isEmpty)
        model.tick()
        model.toggleSelected()
        #expect(store.passages(trackURI: next.uri).map(\.text) == ["Tek satır"])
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

    @Test func remembersWhatItShowedAfterReopening() async throws {
        let suite = "app.dize.DizeTests.encounters"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try LineStore(inMemory: true)
        let old = store.insert(track: song, date: monthAgo)
        (old.text, old.time) = ("Satır", 15.5)
        try store.save()

        var shown = 0
        for _ in 1...2 {  // Dize is opened twice on the same day.
            let listening = Listening.preview(track: song, lyrics: nil, status: .ready, position: 15.6, isPlaying: true)
            let encounters = EncounterController(listening: listening, store: store, defaults: defaults, isBusy: { false }) { _, _ in shown += 1; return true }
            encounters.reschedule()
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(shown == 1)
    }

    @Test func speaksNaturally() {
        let calendar = Calendar.current
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
        let lastNight = calendar.date(byAdding: .hour, value: -13, to: noon)!
        #expect(EncounterController.message(savedAt: lastNight, now: noon) == "You underlined this yesterday")
        #expect(EncounterController.message(savedAt: calendar.date(byAdding: .month, value: -3, to: noon)!, now: noon) == "You underlined this 3 months ago")
    }
}

@MainActor
struct ShortcutTests {
    @Test func knowsWhatIsUsable() {
        #expect(Shortcut.standard.problem == nil && Shortcut.standard.label == "⌃⌥L")
        #expect(Shortcut(keyCode: kVK_ANSI_C, modifiers: .command).problem == .needsModifiers)
        #expect(Shortcut(keyCode: kVK_ANSI_K, modifiers: [.control, .option]).problem == .reserved)
        #expect(Shortcut(keyCode: kVK_Space, modifiers: [.command, .shift]).caps == ["⇧", "⌘", "Space"])
        #expect(Shortcut.standard.carbonModifiers == UInt32(controlKey | optionKey))
    }

    @Test func survivesBadSettings() throws {
        let defaults = try #require(UserDefaults(suiteName: "app.dize.DizeTests.shortcut"))
        defer { defaults.removePersistentDomain(forName: "app.dize.DizeTests.shortcut") }
        #expect(Shortcut(in: defaults) == nil)
        let saved = Shortcut(keyCode: kVK_ANSI_Y, modifiers: [.option, .command])
        saved.save(in: defaults)
        #expect(Shortcut(in: defaults) == saved)
        defaults.set([kVK_ANSI_C, Int(NSEvent.ModifierFlags.command.rawValue)], forKey: "shortcut")
        #expect(Shortcut(in: defaults) == nil)
    }

    @Test func recorderAppliesOnlyGoodShortcuts() {
        var applied: [String] = [], isTaken = false
        let recorder = ShortcutRecorder { applied.append($0.label); return !isTaken }
        recorder.hold(.command)
        recorder.press(kVK_ANSI_C)
        #expect(applied.isEmpty && recorder.message == nil)
        recorder.hold([.control, .option, .capsLock])
        recorder.press(kVK_ANSI_J)
        #expect(applied.isEmpty && recorder.message?.hasPrefix("J already") == true)
        recorder.press(kVK_ANSI_Y)
        #expect(applied == ["⌃⌥Y"] && recorder.succeeded)
        isTaken = true
        recorder.press(kVK_ANSI_U)
        #expect(!recorder.succeeded && recorder.message == "⌃⌥U is in use by another app")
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

    /// Settings of their own, so tests never touch the real panel position.
    private let defaults = UserDefaults(suiteName: "app.dize.DizeTests")!
    private final class Mouse { var location = NSPoint.zero }
    private let mouse = Mouse()

    private func makePeek(inNotch: Bool = false, status: Listening.Status = .ready, held: @escaping () -> Bool) throws -> PeekController {
        defaults.removePersistentDomain(forName: "app.dize.DizeTests")
        defaults.set(inNotch, forKey: "lyricsInNotch")
        let listening = Listening.preview(track: song, lyrics: SyncedLyrics(lrc: lrc), status: status, position: 27)
        return PeekController(model: PeekModel(listening: listening, store: try LineStore(inMemory: true)), defaults: defaults,
                              mouseLocation: { [mouse] in mouse.location }, isStillHeld: held)
    }

    private func click(_ type: NSEvent.EventType, _ panel: NSPanel, at screen: NSPoint) async throws {
        mouse.location = screen
        let event = try #require(NSEvent.mouseEvent(
            with: type, location: panel.convertPoint(fromScreen: screen), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        panel.sendEvent(event)
        try await Task.sleep(for: .milliseconds(40))
    }

    @Test func shortcutCanBeChanged() async throws {
        let peek = try makePeek { true }
        let old = HotKey.nextID
        #expect(peek.start())
        defer { peek.stop() }
        let new = HotKey.nextID
        #expect(peek.setShortcut(Shortcut(keyCode: kVK_F9, modifiers: [.control, .shift])))
        send(kEventHotKeyPressed, id: old)
        #expect(!peek.isShowing)
        send(kEventHotKeyPressed, id: new)
        #expect(peek.isShowing)
        send(kEventHotKeyPressed, id: new + 2)  // K, now with the new modifiers.
        #expect(peek.model.feedback == "Underlined")
        send(kEventHotKeyReleased, id: new)
        #expect(Shortcut(in: defaults)?.label == "⌃⇧F9")

        peek.setPinned(false)
        let paused = HotKey.nextID
        peek.resumeShortcut()
        peek.pauseShortcut()
        send(kEventHotKeyPressed, id: paused)
        #expect(!peek.isShowing)
    }

    @Test func tapHoldAndTapInNotch() async throws {
        let peek = try makePeek(inNotch: true) { true }
        let id = HotKey.nextID
        #expect(peek.start())
        defer { peek.stop() }
        send(kEventHotKeyPressed, id: id)
        #expect(peek.notch.state.stage == .line && !peek.panel.isVisible)
        send(kEventHotKeyReleased, id: id)
        #expect(peek.model.isPinned && peek.notch.state.stage == .line && !peek.pinnedPanel.isVisible)
        #expect(peek.notch.panel.isVisible && peek.notch.panel.ignoresMouseEvents && peek.notch.handle.isVisible)
        #expect(peek.notch.panel.frame.maxY == peek.notch.panel.screen?.frame.maxY)  // Over the menu bar.
        send(kEventHotKeyPressed, id: id + 2)  // K
        #expect(peek.model.selectedIsSaved)

        send(kEventHotKeyPressed, id: id)
        #expect(peek.notch.state.stage == .line)
        try await Task.sleep(for: hold)
        #expect(peek.notch.state.stage == .expanded)
        send(kEventHotKeyReleased, id: id)
        #expect(peek.notch.state.stage == .line && peek.model.isPinned)
        #expect(NotchSpace.shared.contains(peek.notch.panel) && peek.notch.panel.isVisible)

        send(kEventHotKeyPressed, id: id)
        send(kEventHotKeyReleased, id: id)
        #expect(peek.notch.state.stage == .closed && !peek.notch.handle.isVisible)
        try await Task.sleep(for: .milliseconds(600))
        #expect(!peek.notch.panel.isVisible)

        // Closing and reopening must not send it back to the ordinary desktops.
        peek.setPinned(true)
        try await Task.sleep(for: .milliseconds(300))
        #expect(NotchSpace.shared.contains(peek.notch.panel) && !NotchSpace.shared.contains(peek.notch.handle))
    }

    @Test func holdOnlyPeeksInNotch() async throws {
        let peek = try makePeek(inNotch: true) { true }
        let id = HotKey.nextID
        #expect(peek.start())
        defer { peek.stop() }
        send(kEventHotKeyPressed, id: id)
        try await Task.sleep(for: hold)
        #expect(peek.notch.state.stage == .expanded && !peek.panel.isVisible)
        send(kEventHotKeyReleased, id: id)
        #expect(peek.notch.state.stage == .closed && !peek.isShowing)
    }

    @Test func dragsIntoTheNotchAndOut() async throws {
        let peek = try makePeek { true }
        peek.setPinned(true)
        defer { peek.stop() }
        try await Task.sleep(for: .milliseconds(300))
        let free = peek.pinnedPanel, start = NSPoint(x: free.frame.midX, y: free.frame.minY + 90)
        let screen = NSScreen.containing(start), notch = screen.notch
        try await click(.leftMouseDown, free, at: start)
        try await click(.leftMouseDragged, free, at: NSPoint(x: start.x - 20, y: start.y + 20))
        try await click(.leftMouseDragged, free, at: NSPoint(x: notch.midX, y: screen.frame.midY))
        #expect(peek.notch.state.stage == .closed && peek.pinnedPanel.frame.midX != start.x)
        try await click(.leftMouseDragged, free, at: NSPoint(x: notch.midX, y: notch.minY - 60))
        #expect(peek.notch.state.stage == .target && !peek.model.isInNotch)
        try await click(.leftMouseUp, free, at: NSPoint(x: notch.midX, y: notch.minY - 60))
        #expect(peek.model.isInNotch && peek.notch.state.stage == .line && defaults.bool(forKey: "lyricsInNotch"))
        try await Task.sleep(for: .milliseconds(300))
        #expect(!free.isVisible && peek.notch.handle.frame == notch.integral)

        let handle = peek.notch.handle, grab = NSPoint(x: notch.midX, y: notch.midY)
        try await click(.leftMouseDown, handle, at: grab)
        try await click(.leftMouseDragged, handle, at: NSPoint(x: grab.x, y: grab.y - 10))
        #expect(peek.model.isInNotch)  // A small tug isn't enough.
        try await click(.leftMouseDragged, handle, at: NSPoint(x: grab.x, y: notch.minY - 40))
        #expect(!peek.model.isInNotch && peek.notch.state.stage == .target && free.isVisible && handle.isVisible)
        let drop = NSPoint(x: grab.x - 300, y: screen.frame.midY)
        try await click(.leftMouseDragged, handle, at: drop)
        #expect(peek.notch.state.stage == .closed && free.frame.contains(drop))
        try await click(.leftMouseUp, handle, at: drop)
        #expect(!handle.isVisible && !defaults.bool(forKey: "lyricsInNotch") && peek.model.isPinned && free.frame.contains(drop))
    }

    @Test func notchFadesUnderTheMouseAndClosesOnClick() async throws {
        let peek = try makePeek(inNotch: true) { true }
        mouse.location = NSPoint(x: 5, y: 5)
        peek.setPinned(true)
        defer { peek.stop() }
        let notch = peek.notch.handle.frame, state = peek.notch.state
        for (point, faded, hovering) in [(NSPoint(x: notch.midX, y: notch.minY - 20), true, false),
                                         (NSPoint(x: notch.minX - 30, y: notch.midY), true, false),  // Over the menu bar.
                                         (NSPoint(x: notch.midX, y: notch.midY), false, true),
                                         (NSPoint(x: notch.midX, y: notch.minY - 200), false, false)] {
            mouse.location = point
            try await Task.sleep(for: .milliseconds(250))
            #expect(state.isFaded == faded && state.isHovering == hovering)
        }
        try await click(.leftMouseDown, peek.notch.handle, at: NSPoint(x: notch.midX, y: notch.midY))
        try await click(.leftMouseUp, peek.notch.handle, at: NSPoint(x: notch.midX, y: notch.midY))
        #expect(!peek.model.isPinned && state.stage == .closed)
    }

    @Test func notchMakesRoomForTheVolumeIndicator() async throws {
        let peek = try makePeek(inNotch: true) { true }
        peek.setPinned(true)
        defer { peek.stop() }
        peek.notch.stepAside(for: 0.4)
        try await Task.sleep(for: .milliseconds(250))
        peek.notch.stepAside(for: 0.4)  // Still turning it up.
        try await Task.sleep(for: .milliseconds(250))
        #expect(peek.notch.state.isAside && peek.notch.state.stage == .line)
        try await Task.sleep(for: .milliseconds(350))
        #expect(!peek.notch.state.isAside)
    }

    @Test func messagesLeaveTheNotch() async throws {
        let peek = try makePeek(inNotch: true, status: .silent) { true }
        mouse.location = NSPoint(x: 5, y: 5)
        peek.messageLifetime = 0.3
        peek.setPinned(true)
        defer { peek.stop() }
        #expect(peek.notch.state.stage == .line)
        try await Task.sleep(for: .milliseconds(700))
        #expect(peek.notch.state.stage == .closed && peek.model.isPinned && peek.notch.handle.isVisible)
        mouse.location = NSPoint(x: peek.notch.handle.frame.midX, y: peek.notch.handle.frame.midY)
        try await Task.sleep(for: .milliseconds(400))
        #expect(peek.notch.state.stage == .line)
    }

    @Test func encounterComesOutOfTheNotch() async throws {
        let card = EncounterCard(lines: ["Birinci satır"], message: "You underlined this yesterday")
        let free = try makePeek { true }
        #expect(!free.showEncounter(card, for: 0.2))
        let peek = try makePeek(inNotch: true) { true }
        defer { peek.stop() }
        #expect(peek.showEncounter(card, for: 0.2) && peek.notch.state.stage == .encounter && !peek.notch.handle.isVisible)
        try await Task.sleep(for: .milliseconds(400))
        #expect(peek.notch.state.stage == .closed)
    }

    @Test func pinnedPanelIsDraggedRememberedAndClosed() async throws {
        let peek = try makePeek { true }
        peek.setPinned(true)
        defer { peek.stop() }
        let panel = peek.pinnedPanel, start = panel.frame.origin
        #expect(panel.contentView?.acceptsFirstMouse(for: nil) == true)
        try await Task.sleep(for: .milliseconds(300))

        let grab = NSPoint(x: start.x + 200, y: start.y + 90)
        try await click(.leftMouseDown, panel, at: grab)
        for step in 1...6 { try await click(.leftMouseDragged, panel, at: NSPoint(x: grab.x - 50 * Double(step), y: grab.y + 30 * Double(step))) }
        try await click(.leftMouseUp, panel, at: NSPoint(x: grab.x - 300, y: grab.y + 180))
        let moved = panel.frame.origin
        #expect(abs(moved.x - (start.x - 300)) <= 50 && abs(moved.y - (start.y + 180)) <= 30 && moved != start)

        peek.setPinned(false)
        try await Task.sleep(for: .milliseconds(300))
        peek.setPinned(true)
        #expect(panel.frame.origin == moved)
        try await Task.sleep(for: .milliseconds(300))

        // Dragged far off screen it stops at the edge.
        try await click(.leftMouseDown, panel, at: NSPoint(x: moved.x + 200, y: moved.y + 90))
        for x in [100.0, 20, 1] { try await click(.leftMouseDragged, panel, at: NSPoint(x: x, y: moved.y + 90)) }
        try await click(.leftMouseUp, panel, at: NSPoint(x: 1, y: moved.y + 90))
        #expect(NSScreen.screens.contains { $0.visibleFrame.contains(panel.frame) })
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
            try write(PinnedView(model: model, drag: { _ in }) {}, "pinned-\(name)", 440, 172)
            try write(EncounterView(card: EncounterCard(lines: ["Birinci satır", "İkinci satır"], message: EncounterController.message(savedAt: monthAgo, now: .now)), palette: ArtworkPalette(image: cover)), "encounter-\(name)", 440, 200)
        }
        let missing = PeekModel(listening: .preview(track: song, lyrics: nil, status: .noSyncedLyrics, position: 0), store: store)
        try write(PeekView(model: missing).background(.indigo.gradient), "peek-missing", 740, 440)

        try write(ShortcutView(model: peek, recorder: ShortcutRecorder { _ in true }) {}, "shortcut", 380, 260)
        try write(CollectionEmptyView(status: .needsPermission, shortcut: .standard), "empty", 720, 520)
        store.passages(trackURI: song.uri).first?.note = "Gece yürürken takıldım buna."
        _ = try Underlines(store: store, track: Track(uri: "spotify:track:2", title: "Başka", artist: "Öteki", album: "", duration: 100)).toggle(0, in: lyrics)
        let collection = CollectionView(listening: peek.listening) { .standard }.modelContainer(store.container)
        try write(collection, "collection", 720, 420)
        try write(collection.environment(\.colorScheme, .dark), "collection-dark", 720, 420, dark: true)
    }

    /// The pictures in the README: made-up songs, the app's own views.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
    func renderReadme() async throws {
        func cover(_ colors: [NSColor], _ angle: CGFloat) -> NSImage {
            NSImage(size: NSSize(width: 88, height: 88), flipped: false) { rect in
                NSGradient(colors: colors)!.draw(in: rect, angle: angle)
                return true
            }
        }
        let store = try LineStore(inMemory: true)
        let songs: [(String, String, [String], Int, String, NSImage)] = [
            ("Harbor Lights On", "Paper Rooms", ["and someone hums a song I know", "so I could feel the evening go"], 5, "", cover([.systemTeal, .systemIndigo, .systemOrange], 35)),
            ("Second Floor", "Mina Vale", ["we moved the table to the window"], 1, "The first week in the new flat.", cover([.systemPink, .systemPurple], 70)),
            ("Slow Tram", "Nine Winters", ["your stop was three before the end"], 2, "", cover([.systemYellow, .systemGreen, .systemTeal], 120)),
        ]
        for (index, (title, artist, lines, count, note, image)) in songs.enumerated() {
            let url = URL.temporaryDirectory.appending(path: "dize-cover-\(index).png")
            try NSBitmapImageRep(data: try #require(image.tiffRepresentation))?.representation(using: .png, properties: [:])?.write(to: url)
            let track = Track(uri: "demo:\(index)", title: title, artist: artist, album: "", duration: 200, artworkURL: url)
            let line = store.insert(track: track, date: Calendar.current.date(byAdding: .day, value: -index * 9, to: .now)!)
            (line.text, line.count, line.note) = (lines.joined(separator: "\n"), count, note)
        }
        try store.save()
        let listening = Listening.preview(track: song, lyrics: nil, status: .ready, position: 0)
        let window = NSHostingView(rootView: CollectionView(listening: listening) { .standard }.modelContainer(store.container)
            .background(.white).clipShape(.rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.black.opacity(0.12)))
            .environment(\.colorScheme, .light).padding(1))
        try await show(window, 720, 420) {
            try await Task.sleep(for: .seconds(1.2))
            try save(window, "readme-collection")
        }

        let words = "[00:08.00] the harbor lights are coming on\n[00:10.20] and someone hums a song I know\n[00:12.60] I left my coat beside the water\n[00:15.00] so I could feel the evening go\n[00:17.40] stay a little, stay a little\n[00:20.00] the boats are not in any hurry"
        let lyrics = try #require(SyncedLyrics(lrc: words)), first = songs[0]
        let track = Track(uri: "demo:0", title: first.0, artist: first.1, album: "", duration: 200, artworkURL: URL.temporaryDirectory.appending(path: "dize-cover-0.png"))
        let palette = ArtworkPalette(image: try #require(first.5.cgImage(forProposedRect: nil, context: nil, hints: nil)))
        let model = PeekModel(listening: .preview(track: track, lyrics: lyrics, status: .ready, position: 8.6, palette: palette, isPlaying: true), store: try LineStore(inMemory: true))
        let state = NotchState()
        state.lineWidth = NotchState.lineWidth(for: lyrics)
        model.begin()
        let stage = NSHostingView(rootView: DemoDesktop { NotchView(model: model, notch: state) })
        var steps: [(Double, () -> Void)] = [
            (0.6, { model.isCompact = true; state.preview(.line) }), (2.9, { model.toggleSelected() }),
            (5.2, { model.isCompact = false; state.preview(.expanded) }), (6.6, { model.toggleSelected() }),
            (9.2, { model.isCompact = true; state.preview(.line) }), (10.6, { state.preview(.closed) }),
        ]
        try await show(stage, 720, 350) {
            try await Task.sleep(for: .seconds(0.8))
            model.listening.restartPreview(at: 8.6)
            let start = Date.now
            var times: [String] = []
            while Date.now.timeIntervalSince(start) < 11.6 {
                let now = Date.now.timeIntervalSince(start)
                while let next = steps.first, next.0 <= now { next.1(); steps.removeFirst() }
                model.tick()
                try await Task.sleep(for: .milliseconds(40))
                times.append(String(format: "%.3f", Date.now.timeIntervalSince(start)))
                try save(stage, String(format: "demo-%03d", times.count))
            }
            try times.joined(separator: "\n").write(toFile: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]! + "/demo-times.txt", atomically: true, encoding: .utf8)
        }
    }

    private func show(_ view: NSView, _ width: CGFloat, _ height: CGFloat, while work: () async throws -> Void) async throws {
        view.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        (window.isOpaque, window.backgroundColor) = (false, .clear)
        window.contentView = view
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await work()
    }

    private struct DemoDesktop<Notch: View>: View {
        @ViewBuilder let notch: Notch

        var body: some View {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.36, green: 0.45, blue: 0.6), Color(red: 0.8, green: 0.66, blue: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 16) {
                    Image(systemName: "apple.logo")
                    Text(verbatim: "Finder").bold()
                    Text(verbatim: "File")
                    Text(verbatim: "Edit")
                    Spacer()
                    Image(systemName: "wifi")
                    Image(systemName: "battery.75percent")
                    Text(verbatim: "21:04")
                }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 38)
                notch
            }
        }
    }

    /// Writes the notch in every state, and frame by frame how it grows.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
    func renderNotch() throws {
        let words = "[00:01.00] nobody knew the hour\n[00:05.00] we left the window open\n[00:10.00] and the whole street came in\n[00:15.00] singing something slow\n[00:20.00]\n[00:25.00] and every single light along the water started humming with the band"
        let image = NSImage(size: NSSize(width: 60, height: 60), flipped: false) { rect in
            NSGradient(colors: [.systemTeal, .systemOrange, .systemRed])!.draw(in: rect, angle: 20)
            return true
        }
        let palette = ArtworkPalette(image: try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil)))
        let far = NSScreen.screens[0]
        func make(_ position: Double, _ status: Listening.Status = .ready) throws -> (PeekModel, NotchPresenter) {
            let lyrics = SyncedLyrics(lrc: words)!
            let model = PeekModel(listening: .preview(track: song, lyrics: lyrics, status: status, position: position, palette: palette), store: try LineStore(inMemory: true))
            model.begin()
            let notch = NotchPresenter(model: model)
            notch.state.lineWidth = NotchState.lineWidth(for: lyrics)
            notch.prepare()
            return (model, notch)
        }
        func shoot(_ notch: NotchPresenter, _ name: String, after delay: Double = 0.6) throws {
            RunLoop.main.run(until: .now + delay)
            try save(try #require(notch.panel.contentView), "notch-\(name)")
        }
        let (model, notch) = try make(11.5)
        model.isCompact = true
        notch.show(.line, withHandle: false, on: far)
        for frame in 0..<4 { try shoot(notch, "open-\(frame)", after: 0.07) }
        try shoot(notch, "line")
        model.selectPrevious()
        for frame in 0..<4 { try shoot(notch, "change-\(frame)", after: 0.06) }
        model.toggleSelected()
        try shoot(notch, "saved")
        notch.state.isHovering = true
        try shoot(notch, "hover")
        notch.state.isHovering = false
        model.isCompact = false
        notch.show(.expanded, withHandle: false, on: far)
        for frame in 0..<4 { try shoot(notch, "grow-\(frame)", after: 0.07) }
        try shoot(notch, "expanded")
        notch.show(.target, withHandle: false, on: far)
        try shoot(notch, "target")
        notch.state.encounter = EncounterCard(lines: ["we left the window open", "and the whole street came in"], message: "You underlined this yesterday")
        notch.show(.encounter, withHandle: false, on: far)
        try shoot(notch, "encounter", after: 1.4)
        notch.panel.orderOut(nil)
        let (long, longNotch) = try make(26)
        long.isCompact = true
        longNotch.show(.line, withHandle: false, on: far)
        try shoot(longNotch, "long")
        longNotch.panel.orderOut(nil)
        let (_, silent) = try make(0, .needsPermission)
        silent.show(.line, withHandle: false, on: far)
        try shoot(silent, "message")
        silent.show(.expanded, withHandle: false, on: far)
        try shoot(silent, "message-expanded")
        silent.panel.orderOut(nil)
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
