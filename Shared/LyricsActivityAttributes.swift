import ActivityKit

struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var current: String
        var next: String
        var isPlaying: Bool
        // Optional keeps activities created by 1.0 decodable during an upgrade.
        var appearance: LyricsAppearance? = nil
        var isEstimated: Bool? = nil
    }
    var sessionName = "Lyrics Drive"
}
