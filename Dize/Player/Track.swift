// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

nonisolated struct Track: Equatable, Sendable {
    var uri: String
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var artworkURL: URL?

    /// Ads and podcasts have no lyrics.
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
