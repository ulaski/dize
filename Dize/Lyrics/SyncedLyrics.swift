import Foundation

nonisolated struct LyricLine: Codable, Equatable, Sendable {
    var time: TimeInterval
    var text: String

    var isBlank: Bool { text.isEmpty }
}

/// Zaman damgalı sözler. Satırlar her zaman zamana göre sıralıdır.
nonisolated struct SyncedLyrics: Codable, Equatable, Sendable {
    let lines: [LyricLine]

    /// LRC metnini okur. Zamanlı ve dolu hiçbir satır yoksa `nil` döner.
    init?(lrc: String) {
        let stamp = /\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/
        let offsetTag = /\[offset:\s*([+-]?\d+)\s*\]/.ignoresCase()
        let wordTag = /<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>/

        // LRC'de artı offset sözleri öne çeker.
        let offset = lrc.firstMatch(of: offsetTag).flatMap { Double($0.1) }.map { $0 / 1000 } ?? 0

        var parsed: [LyricLine] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = raw.drop(while: \.isWhitespace)
            var times: [TimeInterval] = []
            while let match = rest.prefixMatch(of: stamp) {
                let fraction = match.3.map { Double("0.\($0)") ?? 0 } ?? 0
                times.append(Double(match.1)! * 60 + Double(match.2)! + fraction)
                rest = rest[match.range.upperBound...].drop(while: \.isWhitespace)
            }
            let text = rest.replacing(wordTag, with: "")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            parsed += times.map { LyricLine(time: max(0, $0 - offset), text: text) }
        }
        guard parsed.contains(where: { !$0.isBlank }) else { return nil }
        lines = parsed.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
    }

    /// Verilen anda söylenen satır; ilk satırdan önce `nil`.
    func index(at position: TimeInterval) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].time <= position { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : low - 1
    }

    /// Altı çizilecek satır. Tuşa genelde satır geçtikten sonra basıldığı için
    /// yeni başlamış satır yerine bir öncekini verir.
    func targetIndex(at position: TimeInterval, grace: TimeInterval = 1.2) -> Int? {
        guard let index = index(at: position - grace) ?? index(at: position) else { return nil }
        return lines[index].isBlank ? filledIndex(before: index) : index
    }

    func filledIndex(before index: Int) -> Int? {
        lines[..<index].lastIndex { !$0.isBlank }
    }

    func filledIndex(after index: Int) -> Int? {
        lines[(index + 1)...].firstIndex { !$0.isBlank }
    }
}
