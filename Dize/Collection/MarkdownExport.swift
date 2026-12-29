// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

enum MarkdownExport {
    static func text(for lines: [SavedLine]) -> String {
        let day = Date.FormatStyle(date: .long, time: .omitted)
        let songs = Dictionary(grouping: lines, by: \.trackURI).values
            .map { $0.sorted { $0.time < $1.time } }
            .sorted { ($0[0].artist, $0[0].title) < ($1[0].artist, $1[0].title) }
        var output = "# " + String(localized: "My Underlines") + "\n"
        for song in songs {
            output += "\n## \(song[0].title) · \(song[0].artist)\n"
            for line in song {
                let count = line.count > 1 ? ", " + String(localized: "\(line.count) times") : ""
                output += "\n" + line.lines.map { "> \($0)" }.joined(separator: "  \n") + "\n\n\(timestamp(line.time)) · \(line.firstSavedAt.formatted(day))\(count)\n"
                if !line.note.isEmpty { output += "\n\(line.note)\n" }
            }
        }
        return output
    }

    static func timestamp(_ time: TimeInterval) -> String {
        let seconds = Int(time)
        return "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)"
    }
}
