import Foundation

nonisolated struct Track: Equatable, Sendable {
    var uri: String
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var artworkURL: URL?

    /// Reklam ve podcast'lerin sözü olmaz.
    var isSong: Bool { uri.hasPrefix("spotify:track:") || uri.hasPrefix("spotify:local:") }
}

nonisolated struct PlaybackSnapshot: Sendable {
    var track: Track?
    var position: TimeInterval
    var isPlaying: Bool
    var capturedAt: ContinuousClock.Instant
}

nonisolated enum PlayerError: Error, Equatable {
    case notRunning
    case notPermitted
    case failed(Int)
}
