// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Observation

/// What is on screen while the lyrics are open: which lines, which one is selected, which are underlined.
@Observable
final class PeekModel {
    let listening: Listening
    /// The lyrics are staying on screen.
    var isPinned = false
    /// The lyrics live in the notch instead of floating freely.
    var isInNotch = false
    var shortcut = Shortcut.standard
    /// Only one line is visible, so the line you see is the line you underline.
    var isCompact = false

    private(set) var currentIndex: Int?
    private(set) var savedKeys: Set<String> = []
    private(set) var feedback: String?
    private(set) var saveFailed = false
    private var targetIndex: Int?
    private var chosenIndex: Int?

    @ObservationIgnored private let store: LineStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var underlines: Underlines?
    @ObservationIgnored private var releaseAt = Date.distantPast

    /// A line selected with J is released after this long, and the selection follows the song again.
    static let selectionLifetime: TimeInterval = 4
    /// Shorter after underlining in the notch, where the only line must catch up with the song.
    static let compactLifetime: TimeInterval = 2

    init(listening: Listening, store: LineStore, now: @escaping () -> Date = { .now }) {
        self.listening = listening
        self.store = store
        self.now = now
    }

    /// The line selected with J, or the line that just passed if none was.
    var selectedIndex: Int? {
        guard let lines = listening.lyrics?.lines else { return nil }
        // Right after a song change the indices can still belong to the previous, longer song.
        func valid(_ index: Int?) -> Int? { index.flatMap { lines.indices.contains($0) ? $0 : nil } }
        if let chosen = valid(chosenIndex) { return chosen }
        if isCompact, let current = valid(currentIndex), !lines[current].isBlank { return current }
        return valid(targetIndex)
    }

    /// The line to show when there is room for only one.
    var lineIndex: Int? {
        guard let index = chosenIndex ?? currentIndex, listening.lyrics?.lines.indices.contains(index) == true else { return nil }
        return index
    }

    var selectedIsSaved: Bool {
        guard let index = selectedIndex, let lines = listening.lyrics?.lines, lines.indices.contains(index) else { return false }
        return isSaved(lines[index])
    }

    /// The lines around the current one; the window slides up along with the selection.
    func visibleRange(count: Int, before: Int) -> Range<Int> {
        guard let total = listening.lyrics?.lines.count else { return 0..<0 }
        let current = currentIndex ?? 0
        // The current line can be from the previous song too, hence the last limit.
        let start = max(0, min(current - before, (selectedIndex ?? current) - (before > 1 ? 1 : 0), total - 1))
        return start..<min(total, start + count)
    }

    func begin() {
        chosenIndex = nil
        feedback = nil
        underlines?.reload()
        savedKeys = underlines?.savedKeys ?? []
        tick()
    }

    func tick() {
        if underlines?.track.uri != listening.track?.uri {
            underlines = listening.track.map { Underlines(store: store, track: $0) }
            savedKeys = underlines?.savedKeys ?? []
            chosenIndex = nil
            feedback = nil
        }
        if now() > releaseAt {
            if chosenIndex != nil { chosenIndex = nil }
            if feedback != nil { feedback = nil }
        }
        let position = listening.position
        let current = listening.lyrics?.index(at: position)
        let target = listening.lyrics?.targetIndex(at: position)
        if current != currentIndex { currentIndex = current }
        if target != targetIndex { targetIndex = target }
    }

    func selectPrevious() {
        guard let lyrics = listening.lyrics, let selected = selectedIndex,
              let previous = lyrics.filledIndex(before: selected) else { return }
        choose(previous, for: Self.selectionLifetime)
        feedback = nil
    }

    func toggleSelected() {
        // A press at the very moment the song changes must not save a line under the previous song.
        guard let lyrics = listening.lyrics, let underlines, underlines.track.uri == listening.track?.uri, let index = selectedIndex else { return }
        // Keep the selection here so that J then moves exactly one line up.
        choose(index, for: isCompact ? Self.compactLifetime : Self.selectionLifetime)
        saveFailed = false
        do {
            feedback = switch try underlines.toggle(index, in: lyrics, date: now()) {
            case .underlined(lines: 1): String(localized: "Underlined")
            case .underlined(let lines): String(localized: "\(lines) lines underlined")
            case .repeated(let count): String(localized: "Underlined \(count) times")
            case .undone: String(localized: "Undone")
            }
        } catch {
            saveFailed = true
            feedback = String(localized: "Couldn’t save: \(error.localizedDescription)")
        }
        savedKeys = underlines.savedKeys
    }

    func isSaved(_ line: LyricLine) -> Bool {
        !line.isBlank && savedKeys.contains(LineStore.key(line.text))
    }

    private func choose(_ index: Int, for lifetime: TimeInterval) {
        chosenIndex = index
        releaseAt = now() + lifetime
    }
}
