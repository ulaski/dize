import Foundation
import SwiftData

/// Altı çizilen bir satır ya da yan yana birkaç satır. Sözün kendisi saklanır; kaynak kapansa da koleksiyon boşalmaz.
/// Bütün alanların varsayılanı var, çünkü iCloud eşitlemesi eklenirse bunu şart koşuyor.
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
            // Varsayılan konum başka uygulamalarla ortak, o yüzden kendi klasörümüzü kullanıyoruz.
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

    /// Nakarat her seferinde birebir aynı yazılmayabiliyor: büyük harf ve noktalama farkını yok sayar.
    /// Şarkının dili bilinmediği için I, İ ve ı da i sayılır; "I love" ile "i love" aynı satırdır.
    static func key(_ text: String) -> String {
        String(text.map { "Iİı".contains($0) ? "i" : $0 }).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}
