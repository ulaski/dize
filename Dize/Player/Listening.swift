import AppKit
import Observation
import OSLog

/// O an ne çaldığını ve sözlerini bilir. Kimse bakmazken Spotify'a sürekli soru sormaz;
/// yalnızca Spotify "bir şey değişti" dediğinde ya da sözlere bakıldığında yenilenir.
@Observable
final class Listening {
    enum Status: Equatable {
        case connecting, notRunning, needsPermission, silent, notASong, unreachable
        case loading, ready, instrumental, noSyncedLyrics, offline
    }

    private(set) var status: Status = .connecting {
        didSet {
            guard status != oldValue else { return }
            Self.log.notice("durum: \(String(describing: self.status), privacy: .public)")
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

    /// Çalan yer koleksiyondan az önce elle açıldı.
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
                // Tek seferlik bir aksama elimizdeki sözleri silmesin.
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
            guard track?.uri == newTrack.uri else { return }  // Bu arada şarkı değişti.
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
            // Kapak gelmezse panel düz koyu kalır, sözlere engel olmaz.
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  track?.artworkURL == url else { return }
            palette = ArtworkPalette(imageData: data)
        }
    }

    #if DEBUG
    static func preview(track: Track, lyrics: SyncedLyrics?, status: Status, position: TimeInterval, palette: ArtworkPalette? = nil) -> Listening {
        let listening = Listening(player: nil)  // Testler gerçek Spotify'a dokunmasın.
        (listening.track, listening.lyrics, listening.status, listening.palette) = (track, lyrics, status, palette)
        listening.snapshot = PlaybackSnapshot(track: track, position: position, isPlaying: false, capturedAt: .now)
        return listening
    }
    #endif
}
