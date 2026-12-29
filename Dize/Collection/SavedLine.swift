// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftData

/// An underlined line, or a few lines next to each other. The text itself is stored, so the collection survives even if the source goes away.
/// Every property has a default because iCloud sync would require it if it is ever added.
@Model
final class SavedLine {
    var text: String = ""
    var previousText: String = ""
    var nextText: String = ""
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var trackURI: String = ""
    var time: Double = 0
    var artworkURL: URL?
    var firstSavedAt: Date = Date.now
    var lastSavedAt: Date = Date.now
    var count: Int = 1
    var note: String = ""

    init(track: Track, date: Date) {
        self.title = track.title
        self.artist = track.artist
        self.album = track.album
        self.trackURI = track.uri
        self.artworkURL = track.artworkURL
        self.firstSavedAt = date
        self.lastSavedAt = date
    }

    var lines: [String] { text.split(separator: "\n").map(String.init) }
}

final class LineStore {
    let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init(inMemory: Bool = false) throws {
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        } else {
            // The default location is shared with other apps, so we use our own folder.
            let folder = URL.applicationSupportDirectory.appending(path: "Dize")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            configuration = ModelConfiguration(url: folder.appending(path: "Dize.store"))
        }
        container = try ModelContainer(for: SavedLine.self, configurations: configuration)
    }

    func passages(trackURI: String) -> [SavedLine] {
        let descriptor = FetchDescriptor<SavedLine>(predicate: #Predicate { $0.trackURI == trackURI })
        return (try? context.fetch(descriptor)) ?? []
    }

    func insert(track: Track, date: Date) -> SavedLine {
        let line = SavedLine(track: track, date: date)
        context.insert(line)
        return line
    }

    func delete(_ line: SavedLine) { context.delete(line) }

    func save() throws { try context.save() }

    /// A chorus is not always written the same way each time, so case and punctuation are ignored.
    /// The song's language is unknown, so I, İ and ı all count as i; "I love" and "i love" are the same line.
    static func key(_ text: String) -> String {
        String(text.map { "Iİı".contains($0) ? "i" : $0 }).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}
