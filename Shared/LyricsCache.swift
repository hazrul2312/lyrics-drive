import Foundation

/// A bounded, device-local cache of complete timed lyrics, never credentials.
struct LyricsCache: Codable, Sendable {
    struct Entry: Codable, Sendable {
        var trackID: String
        var duration: TimeInterval
        var lines: [LyricLine]
        var savedAt: Date
    }
    private(set) var entries: [Entry] = []
    static let maximumTracks = 30
    static let maximumBytes = 512_000
    static let lifetime: TimeInterval = 30 * 24 * 3600

    func lyrics(for track: Playback, at now: Date) -> [LyricLine]? {
        entries.last(where: {
            $0.trackID == track.id && abs($0.duration - track.duration) < 0.5
                && now.timeIntervalSince($0.savedAt) >= -60
                && now.timeIntervalSince($0.savedAt) < Self.lifetime
        })?.lines
    }

    mutating func remember(_ lines: [LyricLine], for track: Playback, at now: Date) {
        guard !lines.isEmpty, track.duration.isFinite, track.duration > 0,
            lines.allSatisfy({ $0.time.isFinite && $0.time >= 0 }) else { return }
        let entry = Entry(trackID: track.id, duration: track.duration, lines: lines, savedAt: now)
        // Skip pathological responses without evicting useful previously cached songs.
        guard let encoded = try? JSONEncoder().encode(entry), encoded.count < Self.maximumBytes / 2 else { return }
        entries.removeAll { $0.trackID == track.id || now.timeIntervalSince($0.savedAt) >= Self.lifetime }
        entries.append(entry)
        while entries.count > Self.maximumTracks { entries.removeFirst() }
        while !entries.isEmpty, ((try? JSONEncoder().encode(self).count) ?? Int.max) > Self.maximumBytes {
            entries.removeFirst()
        }
    }
}
