// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftData
import SwiftUI

/// Briefly shows a line you underlined in the past when the song reaches it. Does not poll
/// Spotify: it sleeps until the next line is due, then checks the position once on waking.
final class EncounterController {
    private let listening: Listening
    private let store: LineStore
    private let isBusy: () -> Bool
    private let showInNotch: (EncounterCard, TimeInterval) -> Bool
    private var waiting: Task<Void, Never>?
    private var isVerifying = false
    private let defaults: UserDefaults
    private(set) var panel: NSPanel?

    var isEnabled = true { didSet { reschedule() } }

    init(listening: Listening, store: LineStore, defaults: UserDefaults = .standard, isBusy: @escaping () -> Bool,
         showInNotch: @escaping (EncounterCard, TimeInterval) -> Bool) {
        self.listening = listening
        self.store = store
        self.defaults = defaults
        self.isBusy = isBusy
        self.showInNotch = showInNotch
        listening.didRefresh = { [weak self] in self?.reschedule() }
    }

    func reschedule() {
        guard !isVerifying else { return }
        waiting?.cancel()
        waiting = nil
        guard isEnabled, listening.isPlaying, next() != nil else { return }
        waiting = Task { [weak self] in
            while !Task.isCancelled, let self, self.listening.isPlaying, let line = self.next() {
                let delay = line.time - self.listening.position
                if delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled else { return }
                    self.isVerifying = true
                    await self.listening.refresh()
                    self.isVerifying = false
                    // If the song was scrubbed in the meantime, work it out again.
                    guard self.listening.track?.uri == line.trackURI,
                          abs(self.listening.position - line.time) < 2 else { continue }
                }
                self.remember(line)
                if !self.isBusy(), !self.listening.wasJustRequested { self.show(line) }
            }
        }
    }

    private func next() -> SavedLine? {
        guard let track = listening.track else { return nil }
        let shown = lastShown
        return Self.next(in: store.passages(trackURI: track.uri), position: listening.position, now: .now) { shown[Self.key($0)] }
    }

    /// Saved, so that quitting and reopening Dize doesn't bring the same line back on the same day.
    private var lastShown: [String: Date] { defaults.dictionary(forKey: "lastShown") as? [String: Date] ?? [:] }

    private func remember(_ line: SavedLine) {
        var today = lastShown.filter { Calendar.current.isDateInToday($0.value) }
        today[Self.key(line)] = .now
        defaults.set(today, forKey: "lastShown")
    }

    private static func key(_ line: SavedLine) -> String {
        "\(line.trackURI) \(line.firstSavedAt.timeIntervalSinceReferenceDate)"
    }

    /// The next encounter. Skips lines underlined today and lines already shown today.
    static func next(in lines: [SavedLine], position: TimeInterval, now: Date, lastShown: (SavedLine) -> Date?) -> SavedLine? {
        lines.filter { line in
            line.time > position - 1
                && !Calendar.current.isDate(line.firstSavedAt, inSameDayAs: now)
                && !(lastShown(line).map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false)
        }
        .min { $0.time < $1.time }
    }

    static func message(savedAt: Date, now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        // Count days by the calendar, not by hours: a line underlined last night is "yesterday".
        let calendar = Calendar.current
        let when = formatter.localizedString(for: calendar.startOfDay(for: savedAt), relativeTo: calendar.startOfDay(for: now))
        return String(localized: "You underlined this \(when)")
    }

    private func show(_ line: SavedLine) {
        let card = EncounterCard(lines: line.lines, message: Self.message(savedAt: line.firstSavedAt, now: .now))
        let duration = 4 + Double(min(line.lines.count, 3))
        if showInNotch(card, duration) { return }
        let view = EncounterView(card: card, palette: listening.palette)
        let size = NSHostingController(rootView: view).sizeThatFits(in: NSSize(width: 640, height: 400))
        let panel = NSPanel.overlay(size: size, content: view)
        panel.ignoresMouseEvents = true
        let area = NSScreen.withMouse.visibleFrame
        panel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.minY + 48))
        self.panel?.orderOut(nil)
        self.panel = panel
        panel.fadeIn(0.35)
        Task {
            try? await Task.sleep(for: .seconds(duration))
            panel.fadeOut(0.5)
        }
    }
}

/// The lines, underlined as they appear, and when that was.
struct EncounterText: View {
    let card: EncounterCard
    let size: CGFloat
    @State private var isDrawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(card.lines.prefix(3).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: size, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .overlay(alignment: .bottom) {
                        PenStroke().trim(from: 0, to: isDrawn || reduceMotion ? 1 : 0)
                            .stroke(Color.pen, style: .init(lineWidth: 2.5, lineCap: .round))
                            .frame(height: 6).offset(y: 5)
                    }
            }
            Text(card.message).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
        }
        .onAppear { withAnimation(.easeOut(duration: 0.7).delay(0.35)) { isDrawn = true } }
    }
}

struct EncounterView: View {
    let card: EncounterCard
    let palette: ArtworkPalette?

    var body: some View {
        EncounterText(card: card, size: 21)
        .padding(.horizontal, 26)
        .padding(.vertical, 20)
        .frame(maxWidth: 640, alignment: .leading)
        .fixedSize()
        .background { PanelBackground(palette: palette, radius: 20) }
        .environment(\.colorScheme, .dark)
    }
}
