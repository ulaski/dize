// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon
import OSLog

/// Talks to Spotify through Apple Events. Events block until they are answered, so they all
/// run on a separate queue and never freeze the interface. The first event triggers the
/// permission prompt by itself.
///
/// The target is chosen by process ID, not bundle ID: macOS can keep the registration of a
/// Spotify that has quit, and events addressed by bundle ID go to that dead entry.
nonisolated final class SpotifyPlayer: Sendable {
    static let bundleID = "com.spotify.client"
    static let stateChanged = Notification.Name("com.spotify.client.PlaybackStateChanged")

    private static let log = Logger(subsystem: "app.dize.Dize", category: "spotify")
    /// The first request also waits for the permission prompt to be answered, so it gets a long timeout.
    private static let hasAnswered = OSAllocatedUnfairLock(initialState: false)
    private let queue = DispatchQueue(label: "Dize.Spotify", qos: .userInitiated)

    func snapshot() async throws -> PlaybackSnapshot {
        try await run {
            let state = try Self.get("pPlS")?.enumCodeValue
            guard state == Self.code("kPSP") || state == Self.code("kPSp") else {
                return PlaybackSnapshot(track: nil, position: 0, isPlaying: false, capturedAt: .now)
            }
            let track = try Self.currentTrack()
            let position = try Self.get("pPos")?.doubleValue ?? 0
            return PlaybackSnapshot(track: track, position: position,
                                    isPlaying: state == Self.code("kPSP"), capturedAt: .now)
        }
    }

    /// Opens the song, waits for it to load and jumps to the given time.
    func play(uri: String, at time: TimeInterval) async throws {
        if !Self.isRunning { try await Self.launch() }
        try await run {
            let previous = try? Self.currentTrack()
            if previous?.uri != uri {
                try Self.send("spfy", "PCtx", ["----": NSAppleEventDescriptor(string: uri)])
            }
            try Self.send("spfy", "Play")
            let isLoaded = try Self.waitUntil(seconds: 5) {
                guard try Self.get("pPlS")?.enumCodeValue == Self.code("kPSP"),
                      let now = try Self.currentTrack() else { return false }
                // Spotify may play the same song under a different ID depending on the region.
                return now.uri == uri || now.uri != previous?.uri
            }
            // Give up rather than seek in the wrong song.
            guard isLoaded else { throw PlayerError.failed(errAETimeout) }
            // A song that has just opened can swallow the first position request, so we check the result.
            for _ in 0..<4 {
                try Self.set("pPos", to: NSAppleEventDescriptor(double: time))
                Thread.sleep(forTimeInterval: 0.25)
                if let position = try Self.get("pPos")?.doubleValue, abs(position - time) < 2 { return }
            }
        }
    }

    // MARK: - Apple Events

    private func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    private static var processID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first { !$0.isTerminated }?.processIdentifier
    }

    static var isRunning: Bool { processID != nil }

    private static func launch() async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw PlayerError.notRunning
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        try await Task.sleep(for: .seconds(2))
    }

    private static func currentTrack() throws -> Track? {
        let current = property("pTrk")
        guard let uri = try get("ID  ", of: current)?.stringValue, !uri.isEmpty else { return nil }
        let duration = try get("pDur", of: current)?.doubleValue ?? 0
        return Track(
            uri: uri,
            title: try get("pnam", of: current)?.stringValue ?? "",
            artist: try get("pArt", of: current)?.stringValue ?? "",
            album: try get("pAlb", of: current)?.stringValue ?? "",
            // The scripting dictionary says seconds, but Spotify sends milliseconds.
            duration: duration > 10_000 ? duration / 1000 : duration,
            artworkURL: try get("aUrl", of: current)?.stringValue.flatMap(URL.init(string:))
        )
    }

    private static func get(_ name: String, of container: NSAppleEventDescriptor = .null()) throws -> NSAppleEventDescriptor? {
        try send("core", "getd", ["----": property(name, of: container)])
    }

    private static func set(_ name: String, to value: NSAppleEventDescriptor) throws {
        try send("core", "setd", ["----": property(name), "data": value])
    }

    private static func property(_ name: String, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code("prop")), forKeyword: code("want"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code("prop")), forKeyword: code("form"))
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(name)), forKeyword: code("seld"))
        record.setDescriptor(container, forKeyword: code("from"))
        return record.coerce(toDescriptorType: code("obj "))!
    }

    @discardableResult
    private static func send(_ suite: String, _ id: String, _ parameters: [String: NSAppleEventDescriptor] = [:]) throws -> NSAppleEventDescriptor? {
        guard let processID else { throw PlayerError.notRunning }
        let event = NSAppleEventDescriptor(
            eventClass: code(suite), eventID: code(id),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: processID),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        for (key, value) in parameters { event.setParam(value, forKeyword: code(key)) }
        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .neverInteract],
                                        timeout: hasAnswered.withLock(\.self) ? 3 : 60)
            hasAnswered.withLock { $0 = true }
        } catch {
            let status = (error as NSError).code
            log.error("\(suite, privacy: .public)/\(id, privacy: .public) failed: \(status)")
            switch status {
            case errAEEventNotPermitted: throw PlayerError.notPermitted
            case procNotFound, connectionInvalid: throw PlayerError.notRunning
            default: throw PlayerError.failed(status)
            }
        }
        if let number = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, number != 0 {
            throw PlayerError.failed(Int(number))
        }
        return reply.paramDescriptor(forKeyword: code("----"))
    }

    private static func waitUntil(seconds: Double, _ condition: () throws -> Bool) throws -> Bool {
        let deadline = Date.now.addingTimeInterval(seconds)
        while try !condition() {
            guard Date.now < deadline else { return false }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return true
    }

    static func code(_ text: String) -> FourCharCode {
        text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}
