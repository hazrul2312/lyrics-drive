import Foundation

/// Both Spotify playback endpoints use this shape. A missing position must
/// never become an invented zero-second bookmark for offline departure.
enum SpotifyPlaybackResult: Sendable {
    case available(Playback)
    case unavailable(String)

    var playback: Playback? {
        if case .available(let value) = self { return value }
        return nil
    }
    var summary: String {
        switch self {
        case .available(let value): return value.isPlaying ? "Playback status received" : "Paused status received"
        case .unavailable(let reason): return reason
        }
    }

    static func decode(_ data: Data, status: Int, receivedAt: Date) throws -> Self {
        if status == 204 { return .unavailable("No playback session on the server (204)") }
        struct Response: Decodable {
            struct Item: Decodable {
                struct Artist: Decodable { var name: String }
                struct Album: Decodable {
                    struct Image: Decodable { var url: String }
                    var name: String
                    var images: [Image]?
                }
                var id: String?
                var name: String
                var artists: [Artist]?
                var album: Album?
                var duration_ms: Int
                var is_local: Bool?
            }
            var item: Item?
            var progress_ms: Int?
            var is_playing: Bool
            var currently_playing_type: String?
        }
        // Reject non-track objects before decoding their different item shape.
        struct Kind: Decodable { var currently_playing_type: String? }
        let kind = try JSONDecoder().decode(Kind.self, from: data)
        if let type = kind.currently_playing_type, type != "track" {
            return .unavailable("Podcast or ad, no song saved")
        }
        let result = try JSONDecoder().decode(Response.self, from: data)
        guard let item = result.item else { return .unavailable("The session did not provide a song (200, empty item)") }
        guard item.is_local != true, let id = item.id, !id.isEmpty else {
            return .unavailable("Local or unidentified songs are not supported")
        }
        guard let progress = result.progress_ms, progress >= 0,
              item.duration_ms > 0, progress <= item.duration_ms else {
            return .unavailable("No valid playback position for offline use")
        }
        let artists = item.artists?.map(\.name) ?? []
        return .available(Playback(id: id, title: item.name, artist: artists.first ?? "",
            album: item.album?.name ?? "", duration: Double(item.duration_ms) / 1000,
            progress: Double(progress) / 1000, isPlaying: result.is_playing,
            capturedAt: receivedAt, artworkURL: item.album?.images?.first?.url, creditedArtists: artists))
    }
}
