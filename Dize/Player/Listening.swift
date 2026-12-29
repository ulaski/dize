// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import OSLog

/// Knows what is playing right now and its lyrics. Doesn't keep asking Spotify while nobody is looking;
/// it refreshes only when Spotify says "something changed" or when the lyrics are being viewed.
@Observable
final class Listening {
    enum Status: Equatable {
        case connecting, notRunning, needsPermission, silent, notASong, unreachable
        case loading, ready, instrumental, noSyncedLyrics, offline
    }

    private(set) var status: Status = .connecting {
        didSet {
            guard status != oldValue else { return }
            Self.log.notice("status: \(String(describing: self.status), privacy: .public)")
        }
    }
    private(set) var track: Track?
    private(set) var lyrics: SyncedLyrics?
    private(set) var palette: ArtworkPalette?

    private static let log = Logger(subsystem: "app.dize.Dize", category: "listening")
    private var snapshot: PlaybackSnapshot?
    @ObservationIgnored var didRefresh: (() -> Void)?
    @ObservationIgnored private var requestedAt = Date.distantPast
    private var isRefreshing = false
    private var needsAnotherRefresh = false
    private let player: SpotifyPlayer?
    private let service: LyricsService

    init(player: SpotifyPlayer? = SpotifyPlayer(), service: LyricsService = LyricsService()) {
        self.player = player
        self.service = service
    }

    var isPlaying: Bool { snapshot?.isPlaying ?? false }

    /// The current position was just opened by hand from the collection.
    var wasJustRequested: Bool { Date.now.timeIntervalSince(requestedAt) < 10 }

    var position: TimeInterval {
        guard let snapshot else { return 0 }
        guard snapshot.isPlaying else { return snapshot.position }
        return snapshot.position + (ContinuousClock.now - snapshot.capturedAt) / .seconds(1)
    }

    func start() {
        DistributedNotificationCenter.default().addObserver(
            forName: SpotifyPlayer.stateChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        Task { await refresh() }
    }

    func refresh() async {
        guard let player else { return }
        guard !isRefreshing else { needsAnotherRefresh = true; return }
        isRefreshing = true
        repeat {
            needsAnotherRefresh = false
            do {
                apply(try await player.snapshot())
            } catch PlayerError.notRunning {
                clear(.notRunning)
            } catch PlayerError.notPermitted {
                clear(.needsPermission)
            } catch {
                // A one-off hiccup should not wipe the lyrics we already have.
                if track == nil { clear(.unreachable) }
            }
        } while needsAnotherRefresh
        isRefreshing = false
        didRefresh?()
    }

    func play(_ uri: String, at time: TimeInterval) async throws {
        requestedAt = .now
        try await player?.play(uri: uri, at: time)
    }

    private func clear(_ status: Status) {
        self.status = status
        track = nil
        lyrics = nil
        palette = nil
        snapshot = nil
    }

    private func apply(_ new: PlaybackSnapshot) {
        guard let newTrack = new.track else { return clear(.silent) }
        guard newTrack.isSong else { return clear(.notASong) }
        snapshot = new
        if newTrack.uri != track?.uri || status == .offline { loadLyrics(for: newTrack) }
    }

    private func loadLyrics(for newTrack: Track) {
        if newTrack.artworkURL != track?.artworkURL || palette == nil { loadPalette(for: newTrack) }
        track = newTrack
        lyrics = nil
        status = .loading
        Task {
            let result = try? await service.lyrics(for: newTrack)
            guard track?.uri == newTrack.uri else { return }  // The song changed in the meantime.
            switch result {
            case .synced(let found): (lyrics, status) = (found, .ready)
            case .instrumental: status = .instrumental
            case .unavailable: status = .noSyncedLyrics
            case nil: status = .offline
            }
        }
    }

    private func loadPalette(for newTrack: Track) {
        palette = nil
        guard let url = newTrack.artworkURL else { return }
        Task {
            // Without a cover the panel stays plain dark; the lyrics are not affected.
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  track?.artworkURL == url else { return }
            palette = ArtworkPalette(imageData: data)
        }
    }

    #if DEBUG
    func previewNext(_ track: Track, _ lyrics: SyncedLyrics) { (self.track, self.lyrics) = (track, lyrics) }

    func restartPreview(at position: TimeInterval) {
        snapshot = track.map { PlaybackSnapshot(track: $0, position: position, isPlaying: true, capturedAt: .now) }
    }

    static func preview(track: Track, lyrics: SyncedLyrics?, status: Status, position: TimeInterval, palette: ArtworkPalette? = nil,
                        isPlaying: Bool = false) -> Listening {
        let listening = Listening(player: nil)  // Keep tests away from the real Spotify.
        (listening.track, listening.lyrics, listening.status, listening.palette) = (track, lyrics, status, palette)
        listening.snapshot = PlaybackSnapshot(track: track, position: position, isPlaying: isPlaying, capturedAt: .now)
        return listening
    }
    #endif
}
