import Foundation

struct LyricLine: Codable, Hashable, Identifiable, Sendable {
    var time: TimeInterval
    var text: String
    var id: String { "\(time):\(text)" }
}

enum LRCParser {
    static func parse(_ text: String) -> [LyricLine] {
        let timestamp = try! NSRegularExpression(pattern: #"\[(\d+):(\d{2}(?:\.\d{1,3})?)\]"#)
        let offsetPattern = try! NSRegularExpression(pattern: #"\[offset:([+-]?\d+)\]"#, options: .caseInsensitive)
        let full = text as NSString
        let offsetMatch = offsetPattern.firstMatch(in: text, range: NSRange(location: 0, length: full.length))
        let offset = offsetMatch.flatMap { Double(full.substring(with: $0.range(at: 1))) }.map { $0 / 1000 } ?? 0
        var result: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            let source = raw as NSString
            let matches = timestamp.matches(in: raw, range: NSRange(location: 0, length: source.length))
            guard let last = matches.last else { continue }
            let words = source.substring(from: NSMaxRange(last.range)).trimmingCharacters(in: .whitespacesAndNewlines)
            for match in matches {
                guard let minutes = Double(source.substring(with: match.range(at: 1))),
                      let seconds = Double(source.substring(with: match.range(at: 2))), seconds < 60 else { continue }
                // Positive LRC offset means the lyric should appear earlier.
                result.append(.init(time: max(0, minutes * 60 + seconds - offset), text: words))
            }
        }
        return result.enumerated().sorted {
            $0.element.time == $1.element.time ? $0.offset < $1.offset : $0.element.time < $1.element.time
        }.map(\.element)
    }
}

struct Playback: Codable, Hashable, Sendable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var progress: TimeInterval
    var isPlaying: Bool
    var capturedAt: Date
    var artworkURL: String? = nil
    var creditedArtists: [String]? = nil

    func position(at date: Date, offset: TimeInterval = 0) -> TimeInterval {
        min(duration, max(0, progress + (isPlaying ? max(0, date.timeIntervalSince(capturedAt)) : 0) + offset))
    }
}

struct LyricsSnapshot: Codable, Hashable, Sendable {
    var playback: Playback?
    var lines: [LyricLine]
    var message: String?
    var offset: TimeInterval
    var updatedAt: Date
    // Optional so 1.0/1.1 snapshots remain decodable after an in-place upgrade.
    var isEstimated: Bool? = nil
    var isPreparedResume: Bool? = nil

    static let empty = LyricsSnapshot(playback: nil, lines: [], message: "Play a song in Spotify", offset: 0, updatedAt: .distantPast)

    /// Never treat a transient lookup screen as a completed widget timeline.
    var isLoading: Bool { message == "Finding synced lyrics…" }

    func canReuse(at now: Date) -> Bool {
        !isLoading && (isEstimated != true || isPreparedResume == true) && now.timeIntervalSince(updatedAt) < 15
    }

    /// Keep the original playback anchor: resetting it on every failed poll
    /// would freeze or repeatedly restart the offline lyric clock.
    func offlineFallback() -> LyricsSnapshot? {
        guard playback != nil, !lines.isEmpty, message == nil else { return nil }
        var cached = self
        cached.isEstimated = true
        return cached
    }

    /// A slow widget lookup must not replace newer playback, or undo Stop.
    func supersedes(_ latest: LyricsSnapshot, requestedAt: Date) -> Bool {
        if latest.updatedAt > requestedAt { return false }
        if let incoming = playback, let existing = latest.playback {
            return incoming.capturedAt >= existing.capturedAt
        }
        return true
    }

    func index(at date: Date) -> Int? {
        guard let playback else { return nil }
        let position = playback.position(at: date, offset: offset)
        // Date arithmetic can round a scheduled timestamp just below the line boundary.
        // One millisecond is within the precision of an LRC timestamp.
        return lines.lastIndex { $0.time <= position + 0.001 }
    }

    func display(at date: Date) -> (current: String, next: String) {
        guard let playback else { return (message ?? "Play a song in Spotify", "") }
        if playback.isPlaying, date >= playback.capturedAt.addingTimeInterval(playback.duration - playback.progress) {
            if isEstimated == true { return ("This song has likely ended", "Waiting for internet to sync the next song") }
            return ("Syncing the next song…", "If this does not change, start lyrics on your phone")
        }
        if let message { return (message, "") }
        let song = playback.title.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? playback.title
        let artist = playback.artist.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? playback.artist
        let songDetails = artist.isEmpty ? song : "\(song)\n\(artist)"
        guard let index = index(at: date) else { return (songDetails, "") }
        guard !lines[index].text.isEmpty else { return (songDetails, "") }
        let current = lines[index].text
        let next = lines.indices.contains(index + 1) ? lines[index + 1].text : ""
        return (current.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? current,
                next.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? next)
    }

    func changeDates(after now: Date) -> [Date] {
        guard let playback, playback.isPlaying else { return [] }
        let end = playback.capturedAt.addingTimeInterval(playback.duration - playback.progress)
        var dates = lines.map {
            playback.capturedAt.addingTimeInterval($0.time - playback.progress - offset)
        }.filter { $0 > now && $0 < end }
        if end > now { dates.append(end) }
        return Array(Set(dates)).sorted()
    }

    /// Reload only when playback changes materially; each lyric line is pre-scheduled.
    func needsNewTimeline(comparedTo previous: LyricsSnapshot?, at now: Date) -> Bool {
        guard let previous else { return true }
        guard let a = playback, let b = previous.playback else { return playback != previous.playback || message != previous.message }
        return a.id != b.id || a.isPlaying != b.isPlaying || lines != previous.lines
            || isEstimated != previous.isEstimated
            || message != previous.message || offset != previous.offset
            || abs(a.position(at: now) - b.position(at: now)) > 1.5
    }
}

struct LyricsAppearance: Codable, Hashable, Sendable {
    enum Typeface: String, Codable, CaseIterable, Sendable {
        case system, rounded, serif, monospaced
        var label: String {
            switch self {
            case .system: return "System"
            case .rounded: return "Rounded"
            case .serif: return "Serif"
            case .monospaced: return "Monospaced"
            }
        }
    }
    var typeface: Typeface = .system
    var fontSize: Double = 28
    var showTitle: Bool = false
    var showNextLine: Bool = false
    var animate: Bool = true
    static let standard = LyricsAppearance()
}
