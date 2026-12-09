import Foundation

struct NowPlaying: Equatable {
    let trackID: String
    let title: String
    let artists: [String]
    let album: String
    let duration: TimeInterval
    let artURL: URL?
    let progress: TimeInterval
    let isPlaying: Bool
    let fetchedAt: Date   // when `progress` was true
}

enum PlaybackState {
    case track(NowPlaying)
    case nothing(String)
}

/// Asks Spotify's Web API what's playing right now on any of your devices.
enum SpotifyAPI {
    enum APIError: Error { case rateLimited, forbidden, http(Int) }

    private static let url = URL(string: "https://api.spotify.com/v1/me/player/currently-playing")!

    static func currentlyPlaying(auth: SpotifyAuth) async throws -> PlaybackState {
        var token = try await auth.validAccessToken()
        var (data, status, at) = try await fetch(token)
        if status == 401 {
            token = try await auth.validAccessToken(forceRefresh: true)
            (data, status, at) = try await fetch(token)
        }

        switch status {
        case 204: return .nothing("Play something on Spotify")
        case 200: break
        case 429: throw APIError.rateLimited
        case 403: throw APIError.forbidden
        default: throw APIError.http(status)
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let r = try decoder.decode(Response.self, from: data)

        guard r.currentlyPlayingType == "track", let item = r.item else {
            switch r.currentlyPlayingType {
            case "ad": return .nothing("Ad playing…")
            case "episode": return .nothing("No lyrics for podcasts")
            default: return .nothing("Play something on Spotify")
            }
        }

        let images = item.album?.images ?? []
        return .track(NowPlaying(
            trackID: item.id ?? item.uri ?? item.name,
            title: item.name,
            artists: (item.artists ?? []).map(\.name),
            album: item.album?.name ?? "",
            duration: Double(item.durationMs) / 1000,
            artURL: (images.count > 1 ? Optional(images[1]) : images.first).flatMap { URL(string: $0.url) },
            progress: Double(r.progressMs ?? 0) / 1000,
            isPlaying: r.isPlaying,
            fetchedAt: at
        ))
    }

    /// Returns the body, status code and the midpoint of the request (best guess of when Spotify sampled the position).
    private static func fetch(_ token: String) async throws -> (Data, Int, Date) {
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 10
        let sent = Date()
        let (data, response) = try await URLSession.shared.data(for: req)
        let mid = sent.addingTimeInterval(Date().timeIntervalSince(sent) / 2)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0, mid)
    }

    private struct Response: Decodable {
        let isPlaying: Bool
        let progressMs: Int?
        let currentlyPlayingType: String?
        let item: Item?

        struct Item: Decodable {
            let id: String?
            let uri: String?
            let name: String
            let durationMs: Int
            let artists: [Artist]?
            let album: Album?
        }
        struct Artist: Decodable { let name: String }
        struct Album: Decodable { let name: String?; let images: [Image]? }
        struct Image: Decodable { let url: String }
    }
}
