// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftData

/// The lines underlined while listening to one song. Neighboring lines are kept as one passage;
/// pressing the same line again undoes what was done during this listen.
final class Underlines {
    enum Outcome: Equatable {
        case underlined(lines: Int)
        case repeated(count: Int)
        case undone
    }

    private struct Passage {
        var indices: [Int]
        var record: SavedLine
    }

    let track: Track
    private let store: LineStore
    private var passages: [Passage] = []
    /// Passages from earlier listens that were underlined again in this one, with their previous dates.
    private var repeats: [PersistentIdentifier: Date] = [:]
    private(set) var savedKeys: Set<String> = []

    init(store: LineStore, track: Track) {
        self.store = store
        self.track = track
        reload()
    }

    /// Also accounts for passages that may have been deleted in the collection window.
    @discardableResult
    func reload() -> [SavedLine] {
        let records = store.passages(trackURI: track.uri)
        passages.removeAll { passage in !records.contains { $0 === passage.record } }
        savedKeys = Set(records.flatMap(\.lines).map(LineStore.key))
        return records
    }

    func toggle(_ index: Int, in lyrics: SyncedLyrics, date: Date = .now) throws -> Outcome {
        let records = reload()
        let key = LineStore.key(lyrics.lines[index].text)
        let outcome: Outcome
        if let found = passages.firstIndex(where: { $0.indices.contains { LineStore.key(lyrics.lines[$0].text) == key } }) {
            remove(key, from: found, lyrics: lyrics, date: date)
            outcome = .undone
        } else if let old = records.first(where: { $0.lines.contains { LineStore.key($0) == key } }) {
            if let previousDate = repeats.removeValue(forKey: old.persistentModelID) {
                old.count -= 1
                old.lastSavedAt = previousDate
                outcome = .undone
            } else {
                repeats[old.persistentModelID] = old.lastSavedAt
                old.count += 1
                old.lastSavedAt = date
                outcome = .repeated(count: old.count)
            }
        } else {
            outcome = .underlined(lines: add(index, lyrics: lyrics, date: date))
        }
        try store.save()
        reload()
        return outcome
    }

    /// Adds the line and merges it with the passages right above and below it.
    private func add(_ index: Int, lyrics: SyncedLyrics, date: Date) -> Int {
        let above = take { $0.indices.last == lyrics.filledIndex(before: index) }
        let below = take { $0.indices.first == lyrics.filledIndex(after: index) }
        let indices = (above?.indices ?? []) + [index] + (below?.indices ?? [])
        let record = above?.record ?? below?.record ?? store.insert(track: track, date: date)
        if above != nil, let extra = below?.record {
            if record.note.isEmpty { record.note = extra.note }
            store.delete(extra)
        }
        put(indices, record, lyrics)
        return indices.count
    }

    /// Removing a line from the middle splits the passage in two.
    private func remove(_ key: String, from position: Int, lyrics: SyncedLyrics, date: Date) {
        let passage = passages.remove(at: position)
        let cut = passage.indices.firstIndex { LineStore.key(lyrics.lines[$0].text) == key }!
        let parts = [Array(passage.indices[..<cut]), Array(passage.indices[(cut + 1)...])].filter { !$0.isEmpty }
        guard !parts.isEmpty else { return store.delete(passage.record) }
        for (order, part) in parts.enumerated() {
            put(part, order == 0 ? passage.record : store.insert(track: track, date: date), lyrics)
        }
    }

    private func take(where matches: (Passage) -> Bool) -> Passage? {
        passages.firstIndex(where: matches).map { passages.remove(at: $0) }
    }

    private func put(_ indices: [Int], _ record: SavedLine, _ lyrics: SyncedLyrics) {
        func text(_ index: Int?) -> String { index.map { lyrics.lines[$0].text } ?? "" }
        record.text = indices.map { lyrics.lines[$0].text }.joined(separator: "\n")
        record.time = lyrics.lines[indices[0]].time
        record.previousText = text(lyrics.filledIndex(before: indices[0]))
        record.nextText = text(lyrics.filledIndex(after: indices[indices.count - 1]))
        passages.append(Passage(indices: indices, record: record))
    }
}
