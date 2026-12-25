import Foundation

/// A paused position is a bookmark, never a running playback clock.
struct PreparedSong: Codable, Hashable, Sendable {
    var playback: Playback
    var lines: [LyricLine]
    var preparedAt: Date
    var positionEstimated: Bool? = nil
    static let maximumAge: TimeInterval = 24 * 3600

    static func atDriveEnd(_ snapshot: LyricsSnapshot, now: Date) -> Self? {
        guard var playback = snapshot.playback, snapshot.message == nil,
              snapshot.isEstimated != true, playback.capturedAt <= now else { return nil }
        // Stop runs after the shortcut's Pause action. Only extrapolate from
        // a recent Spotify sample, and never compound an offline estimate.
        let estimated = playback.isPlaying
        if estimated {
            guard now.timeIntervalSince(playback.capturedAt) <= 15 else { return nil }
            playback.progress = playback.position(at: now)
            playback.capturedAt = now
            playback.isPlaying = false
        }
        let result = Self(playback: playback, lines: snapshot.lines,
                          preparedAt: now, positionEstimated: estimated)
        return result.isComplete ? result : nil
    }

    var isComplete: Bool {
        !playback.isPlaying && !lines.isEmpty && playback.duration.isFinite
            && playback.duration > 0 && playback.progress.isFinite
            && playback.progress >= 0 && playback.progress < playback.duration - 1
    }

    func isUsable(at now: Date) -> Bool {
        let age = now.timeIntervalSince(preparedAt)
        return isComplete && age >= -60 && age < Self.maximumAge
    }

    /// Called after the CarPlay automation's Play action. This is explicitly
    /// an estimate until a successful Spotify response confirms playback.
    func resuming(at now: Date, offset: TimeInterval) -> LyricsSnapshot? {
        guard isUsable(at: now) else { return nil }
        var resumed = playback
        resumed.isPlaying = true
        resumed.capturedAt = now
        return .init(playback: resumed, lines: lines, message: nil, offset: offset,
            updatedAt: now, isEstimated: true, isPreparedResume: true)
    }
}
