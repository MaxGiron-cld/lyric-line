import Foundation

struct LyricsResult: Codable {
    var synced: [LyricLine]?
    var plain: String?
    var instrumental: Bool
}

/// Finds synced lyrics on LRCLIB (lrclib.net), a free community lyrics library.
/// Results are saved on the phone, so songs you've heard before work with bad signal.
actor LyricsService {
    static let shared = LyricsService()

    private var memory: [String: LyricsResult] = [:]
    private let folder: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("lyrics")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func lyrics(for track: NowPlaying) async throws -> LyricsResult {
        if let hit = memory[track.trackID] ?? readDisk(track.trackID) {
            memory[track.trackID] = hit
            return hit
        }
        let result = try await lookUp(track)
        memory[track.trackID] = result
        writeDisk(track.trackID, result)
        return result
    }

    // MARK: LRCLIB

    private struct Record: Decodable {
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private func lookUp(_ t: NowPlaying) async throws -> LyricsResult {
        let artist = t.artists.first ?? ""

        // 1) exact match on title + artist + album + length
        let (exactData, exactStatus) = try await get("/api/get", [
            "track_name": t.title,
            "artist_name": artist,
            "album_name": t.album,
            "duration": String(Int(t.duration.rounded())),
        ])
        if exactStatus == 200, let r = try? JSONDecoder().decode(Record.self, from: exactData), has(r) {
            return convert(r)
        } else if exactStatus != 200 && exactStatus != 404 {
            throw URLError(.badServerResponse)
        }

        // 2) looser search, keeping only results about as long as the song
        let (searchData, searchStatus) = try await get("/api/search", [
            "track_name": Self.cleanTitle(t.title),
            "artist_name": artist,
        ])
        guard searchStatus == 200 else { throw URLError(.badServerResponse) }
        let results = (try? JSONDecoder().decode([Record].self, from: searchData)) ?? []
        let best = results
            .filter { abs(($0.duration ?? 0) - t.duration) <= 8 && has($0) }
            .sorted { a, b in
                if (a.syncedLyrics != nil) != (b.syncedLyrics != nil) { return a.syncedLyrics != nil }
                return abs((a.duration ?? 0) - t.duration) < abs((b.duration ?? 0) - t.duration)
            }
            .first
        return best.map { convert($0) } ?? LyricsResult(synced: nil, plain: nil, instrumental: false)
    }

    private func has(_ r: Record) -> Bool {
        r.syncedLyrics?.isEmpty == false || r.plainLyrics?.isEmpty == false || r.instrumental == true
    }

    private func convert(_ r: Record) -> LyricsResult {
        let synced = r.syncedLyrics.map(LRC.parse).flatMap { $0.isEmpty ? nil : $0 }
        return LyricsResult(synced: synced, plain: r.plainLyrics, instrumental: r.instrumental ?? false)
    }

    private func get(_ path: String, _ params: [String: String]) async throws -> (Data, Int) {
        var c = URLComponents(string: "https://lrclib.net" + path)!
        c.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" alone, but servers read it as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var req = URLRequest(url: c.url!)
        req.setValue("LyricLine/1.0 (personal iOS app)", forHTTPHeaderField: "User-Agent") // LRCLIB asks apps to identify themselves
        req.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: req)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// "Song - Remastered 2011" → "Song", "Song (feat. X)" → "Song"
    static func cleanTitle(_ name: String) -> String {
        name
            .replacingOccurrences(of: #"\s*[-–—]\s*(\d{4}\s+)?(remaster(ed)?|live|mono|stereo|radio edit|single version|edit|acoustic|demo|bonus track|from ).*$"#,
                                  with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*[(\[](feat\.?|ft\.?|with)\s[^)\]]*[)\]]"#,
                                  with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: Disk cache

    private func file(_ id: String) -> URL {
        let safe = id.map { $0.isLetter || $0.isNumber ? $0 : "_" }
        return folder.appendingPathComponent(String(safe) + ".json")
    }

    private func readDisk(_ id: String) -> LyricsResult? {
        guard let data = try? Data(contentsOf: file(id)) else { return nil }
        return try? JSONDecoder().decode(LyricsResult.self, from: data)
    }

    private func writeDisk(_ id: String, _ r: LyricsResult) {
        if let data = try? JSONEncoder().encode(r) { try? data.write(to: file(id)) }
    }
}
