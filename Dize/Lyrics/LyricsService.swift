// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

nonisolated enum LyricsResult: Codable, Equatable, Sendable {
    case synced(SyncedLyrics)
    case instrumental
    case unavailable
}

/// Finds lyrics on LRCLIB and keeps what it finds on disk.
actor LyricsService {
    /// LRCLIB asks clients to say who they are and where to find them.
    private static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return "Dize/\(version) (https://github.com/ulaski/dize)"
    }()

    struct Record: Decodable, Sendable {
        var duration: Double?
        var instrumental: Bool?
        var syncedLyrics: String?
    }

    private let session: URLSession
    private let cacheDirectory: URL
    /// Songs LRCLIB has nothing for. Not written to disk: the lyrics may be added later.
    private var missing: Set<String> = []
    /// LRCLIB said we ask too often; leave it alone until then.
    private var quietUntil = Date.distantPast

    init(session: URLSession = .shared, cacheDirectory: URL = .cachesDirectory.appending(path: "Dize/Lyrics")) {
        self.session = session
        self.cacheDirectory = cacheDirectory
    }

    func lyrics(for track: Track) async throws -> LyricsResult {
        if missing.contains(track.uri) { return .unavailable }
        if let known = readCache(track.uri) { return known }
        let result = try await fetch(track)
        if result == .unavailable { missing.insert(track.uri) } else { writeCache(result, for: track.uri) }
        return result
    }

    private func fetch(_ track: Track) async throws -> LyricsResult {
        let exact: Record? = try await request("get", [
            "artist_name": track.artist, "track_name": track.title,
            "album_name": track.album, "duration": String(Int(track.duration.rounded())),
        ])
        if let exact, let result = Self.result(from: exact) { return result }

        var titles = [track.title]
        let plain = Self.simplifiedTitle(track.title)
        if plain != track.title { titles.append(plain) }
        for title in titles {
            let found: [Record] = try await request("search", ["artist_name": track.artist, "track_name": title]) ?? []
            if let best = Self.bestMatch(in: found, duration: track.duration), let result = Self.result(from: best) {
                return result
            }
        }
        return .unavailable
    }

    private func request<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T? {
        guard .now >= quietUntil else { throw URLError(.resourceUnavailable) }
        var components = URLComponents(string: "https://lrclib.net/api/\(path)")!
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        var request = URLRequest(url: components.url!, timeoutInterval: 12)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        let answer = response as? HTTPURLResponse, status = answer?.statusCode ?? 0
        if status == 404 { return nil }
        if status == 429 || status == 503 {
            // Up to 30% longer than asked, so that many clients don't all come back at once.
            let wait = answer?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60
            quietUntil = .now + wait * .random(in: 1...1.3)
        }
        guard status == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func result(from record: Record) -> LyricsResult? {
        if let lrc = record.syncedLyrics, let lyrics = SyncedLyrics(lrc: lrc) { return .synced(lyrics) }
        return record.instrumental == true ? .instrumental : nil
    }

    /// A record with a different duration is another version whose lyrics would drift, so it is dropped.
    static func bestMatch(in records: [Record], duration: TimeInterval, tolerance: TimeInterval = 3) -> Record? {
        records
            .filter { result(from: $0) != nil }
            .compactMap { record in record.duration.map { (record, abs($0 - duration)) } }
            .filter { $0.1 <= tolerance }
            .min { $0.1 < $1.1 }?.0
    }

    /// "Song (feat. X) - 2011 Remaster" → "Song"
    static func simplifiedTitle(_ title: String) -> String {
        let featuring = /\s*[\(\[](?:feat|ft|with)\b[^\)\]]*[\)\]]/.ignoresCase()
        let version = /\s+-\s+[^-]*\b(?:remaster(?:ed)?|version|edit|mix|mono|stereo|live|canlı)\b.*$/.ignoresCase()
        let result = title.replacing(featuring, with: "").replacing(version, with: "")
            .trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? title : result
    }

    private func cacheFile(_ uri: String) -> URL {
        let name = uri.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined().prefix(120)
        return cacheDirectory.appending(path: "\(name).json")
    }

    private func readCache(_ uri: String) -> LyricsResult? {
        guard let data = try? Data(contentsOf: cacheFile(uri)) else { return nil }
        return try? JSONDecoder().decode(LyricsResult.self, from: data)
    }

    private func writeCache(_ result: LyricsResult, for uri: String) {
        // If the cache cannot be written, the lyrics are downloaded again next time.
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(result).write(to: cacheFile(uri), options: .atomic)
    }
}
