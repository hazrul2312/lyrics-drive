import Foundation
import Testing
@testable import LyricsDriveCore

@Test func repeatedTimestampsAndMetadata() {
    let lines = LRCParser.parse("[ar:Test]\n[00:01.50][00:03.000]重复句\n[00:02.00]第二句\n[00:61]invalid\nnot timed")
    #expect(lines.map(\.time) == [1.5, 2, 3])
    #expect(lines.map(\.text) == ["重复句", "第二句", "重复句"])
}

@Test func offsetAndInstrumentalGaps() {
    let lines = LRCParser.parse("[offset:500]\n[00:01.00]line\n[00:02.00]\n")
    #expect(lines.map(\.time) == [0.5, 1.5])
    #expect(lines.last?.text == "")
}

private let origin = Date(timeIntervalSince1970: 1_000_000)

@Test func driveEndSavesOnlyConfirmedPauseOrRecentPlayback() throws {
    let stoppedAt = origin.addingTimeInterval(3)
    let paused = try #require(PreparedSong.atDriveEnd(snapshot(playing: false), now: stoppedAt))
    #expect(paused.playback.progress == 2)
    #expect(paused.positionEstimated == false)
    let estimated = try #require(PreparedSong.atDriveEnd(snapshot(), now: stoppedAt))
    #expect(estimated.playback.progress == 5)
    #expect(estimated.positionEstimated == true)
    let nextDrive = stoppedAt.addingTimeInterval(3600)
    #expect(estimated.resuming(at: nextDrive, offset: 0)?.playback?.position(at: nextDrive) == 5)
    #expect(PreparedSong.atDriveEnd(snapshot(), now: origin.addingTimeInterval(16)) == nil)
    #expect(PreparedSong.atDriveEnd(snapshot(progress: 9), now: stoppedAt) == nil)
    var offline = snapshot()
    offline.isEstimated = true
    #expect(PreparedSong.atDriveEnd(offline, now: stoppedAt) == nil)
}

private func snapshot(playing: Bool = true, progress: Double = 2) -> LyricsSnapshot {
    .init(playback: .init(id: "track", title: "Song", artist: "Artist", album: "Album", duration: 10,
        progress: progress, isPlaying: playing, capturedAt: origin),
        lines: [.init(time: 1, text: "A"), .init(time: 4, text: "B"), .init(time: 7, text: "A")],
        message: nil, offset: 0, updatedAt: origin)
}

@Test func timelineUsesPlaybackAnchorAndIncludesEnd() {
    let dates = snapshot().changeDates(after: origin)
    #expect(dates.map { $0.timeIntervalSince(origin) } == [2, 5, 8])
    #expect(snapshot().display(at: origin.addingTimeInterval(2)).current == "B")
    #expect(snapshot().display(at: origin.addingTimeInterval(5)).next == "")
    #expect(snapshot().display(at: origin.addingTimeInterval(8)).current == "Syncing the next song…")
}

@Test func pauseFreezesPositionAndTimeline() {
    let paused = snapshot(playing: false)
    #expect(paused.changeDates(after: origin).isEmpty)
    #expect(paused.display(at: origin.addingTimeInterval(100)).current == "A")
}

@Test func widgetEntrySelectsNewLineAtFractionalTimestamp() {
    var song = snapshot()
    song.playback?.capturedAt = Date(timeIntervalSince1970: 1_800_000_000)
    song.lines = [.init(time: 2, text: "Old"), .init(time: 3.001, text: "New")]
    let anchor = song.playback!.capturedAt
    let dates = song.changeDates(after: anchor)
    #expect(song.display(at: dates[0]).current == "New")
    #expect(song.display(at: dates[0].addingTimeInterval(-0.003)).current == "Old")
    #expect(song.display(at: dates[1]).current == "Syncing the next song…")
}

@Test func unchangedLongSongDoesNotReplaceItsTimelineEveryMinute() {
    var old = snapshot()
    old.playback?.duration = 180
    var incoming = old
    incoming.updatedAt = origin.addingTimeInterval(70)
    incoming.playback?.capturedAt = incoming.updatedAt
    incoming.playback?.progress = 72
    #expect(!incoming.needsNewTimeline(comparedTo: old, at: incoming.updatedAt))
}

@Test func seekAndPauseInvalidateTimelineButNormalPollDoesNot() {
    let old = snapshot()
    var next = snapshot(progress: 7)
    next.playback?.capturedAt = origin.addingTimeInterval(5)
    next.updatedAt = origin.addingTimeInterval(5)
    #expect(!next.needsNewTimeline(comparedTo: old, at: next.updatedAt))
    next.playback?.progress = 0
    #expect(next.needsNewTimeline(comparedTo: old, at: next.updatedAt))
    var paused = old
    paused.playback?.isPlaying = false
    #expect(paused.needsNewTimeline(comparedTo: old, at: origin))
}

@Test func beforeFirstLineAndTimingOffset() {
    var first = snapshot(progress: 0)
    #expect(first.display(at: origin).current == "Song\nArtist")
    #expect(first.display(at: origin).next == "")
    first.offset = 1
    #expect(first.display(at: origin).current == "A")
    #expect(first.changeDates(after: origin).map { $0.timeIntervalSince(origin) } == [3, 6, 10])
}

@Test func simplifiedLyricsAndInstrumentalShowSongDetails() {
    var value = snapshot(progress: 0)
    value.playback?.title = "愛的故事"
    value.playback?.artist = "歌手"
    value.lines = [.init(time: 1, text: "繁體歌詞"), .init(time: 4, text: ""), .init(time: 8, text: "後來")]
    #expect(value.display(at: origin).current == "爱的故事\n歌手")
    #expect(value.display(at: origin.addingTimeInterval(2)).current == "繁体歌词")
    #expect(value.display(at: origin.addingTimeInterval(5)).current == "爱的故事\n歌手")
}

@Test func loadingSnapshotNeverShortCircuitsRecovery() {
    var loading = snapshot()
    loading.lines = []
    loading.message = "Finding synced lyrics…"
    #expect(!loading.canReuse(at: origin.addingTimeInterval(1)))
    #expect(snapshot().canReuse(at: origin.addingTimeInterval(1)))
    #expect(!snapshot().canReuse(at: origin.addingTimeInterval(16)))
}

@Test func delayedWidgetCannotUndoNewTrackOrStop() {
    let requestStart = origin.addingTimeInterval(1)
    var delayed = snapshot()
    delayed.updatedAt = origin.addingTimeInterval(20)
    var newer = snapshot()
    newer.playback?.id = "new-track"
    newer.updatedAt = origin.addingTimeInterval(10)
    #expect(!delayed.supersedes(newer, requestedAt: requestStart))
    newer.playback = nil
    newer.message = "Lyrics stopped"
    #expect(!delayed.supersedes(newer, requestedAt: requestStart))
    #expect(delayed.supersedes(snapshot(), requestedAt: requestStart))
}

@Test func oldPlaybackAnchorCannotOverwriteNewerPosition() {
    var incoming = snapshot()
    var newer = snapshot()
    newer.playback?.capturedAt = origin.addingTimeInterval(3)
    incoming.updatedAt = origin.addingTimeInterval(10)
    #expect(!incoming.supersedes(newer, requestedAt: origin.addingTimeInterval(5)))
}

@Test func typographyRoundTripsAndDefaultsToLyricsOnly() throws {
    let defaults = LyricsAppearance.standard
    #expect(defaults.fontSize == 28)
    #expect(!defaults.showTitle && !defaults.showNextLine)
    var custom = defaults
    custom.fontSize = 36
    custom.typeface = .rounded
    custom.showNextLine = true
    let restored = try JSONDecoder().decode(LyricsAppearance.self, from: JSONEncoder().encode(custom))
    #expect(restored == custom)
}

@Test func completeLyricCacheSurvivesRestartAndExpires() throws {
    let track = snapshot().playback!
    var cache = LyricsCache()
    cache.remember(snapshot().lines, for: track, at: origin)
    let restored = try JSONDecoder().decode(LyricsCache.self, from: JSONEncoder().encode(cache))
    #expect(restored.lyrics(for: track, at: origin.addingTimeInterval(24 * 3600)) == snapshot().lines)
    #expect(restored.lyrics(for: track, at: origin.addingTimeInterval(LyricsCache.lifetime)) == nil)
    var otherVersion = track
    otherVersion.duration += 10
    #expect(restored.lyrics(for: otherVersion, at: origin) == nil)
}

@Test func cacheEvictsOldSongsAndDoesNotCacheLookupFailures() {
    var cache = LyricsCache()
    let first = snapshot().playback!
    for number in 0...LyricsCache.maximumTracks {
        var track = first
        track.id = "song-\(number)"
        cache.remember(snapshot().lines, for: track, at: origin.addingTimeInterval(Double(number)))
    }
    #expect(cache.entries.count == LyricsCache.maximumTracks)
    #expect(cache.entries.first?.trackID == "song-1")
    cache.remember([], for: first, at: origin)
    #expect(cache.lyrics(for: first, at: origin) == nil)
}

@Test func persistentCacheHasATotalByteBudget() throws {
    var cache = LyricsCache()
    var track = snapshot().playback!
    for number in 0..<30 {
        track.id = "large-\(number)"
        cache.remember([.init(time: 0, text: String(repeating: "x", count: 30_000))], for: track, at: origin)
    }
    #expect(try JSONEncoder().encode(cache).count <= LyricsCache.maximumBytes)
    #expect(cache.lyrics(for: track, at: origin)?.count == 1)
}

private func fullSong() -> LyricsSnapshot {
    .init(playback: .init(id: "offline", title: "Song", artist: "Artist", album: "Album", duration: 240,
        progress: 60, isPlaying: true, capturedAt: origin),
        lines: [.init(time: 0, text: "A"), .init(time: 100, text: "B"), .init(time: 200, text: "C")],
        message: nil, offset: 0, updatedAt: origin)
}

@Test func networkLossKeepsWholeSongClockPastThirtySeconds() throws {
    let offline = try #require(fullSong().offlineFallback())
    #expect(offline.display(at: origin.addingTimeInterval(45)).current == "B")
    #expect(offline.display(at: origin.addingTimeInterval(150)).current == "C")
    #expect(offline.changeDates(after: origin).map { $0.timeIntervalSince(origin) } == [40, 140, 180])
    let retry = try #require(offline.offlineFallback())
    #expect(retry.playback?.capturedAt == origin)
    #expect(retry.updatedAt == origin)
    #expect(retry.display(at: origin.addingTimeInterval(180)).current == "This song has likely ended")
    #expect(!retry.canReuse(at: origin))
    #expect(!retry.needsNewTimeline(comparedTo: offline, at: origin.addingTimeInterval(90)))
}

@Test func offlinePauseRemainsAtLastConfirmedPosition() throws {
    var paused = fullSong()
    paused.playback?.isPlaying = false
    let offline = try #require(paused.offlineFallback())
    #expect(offline.display(at: origin.addingTimeInterval(200)).current == "A")
    #expect(offline.changeDates(after: origin).isEmpty)
    #expect(LyricsSnapshot.empty.offlineFallback() == nil)
}

@Test func reconnectionReconcilesSeekAndClearsEstimatedState() throws {
    let offline = try #require(fullSong().offlineFallback())
    var online = fullSong()
    online.playback?.progress = 10
    online.playback?.capturedAt = origin.addingTimeInterval(150)
    online.updatedAt = origin.addingTimeInterval(150)
    #expect(online.needsNewTimeline(comparedTo: offline, at: online.updatedAt))
    #expect(online.display(at: online.updatedAt).current == "A")
    #expect(online.isEstimated != true)
}

@Test func olderInstalledSnapshotsRemainReadable() throws {
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(fullSong())) as? [String: Any])
    json.removeValue(forKey: "isEstimated")
    let restored = try JSONDecoder().decode(LyricsSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(restored.lines == fullSong().lines)
    #expect(restored.isEstimated == nil)
}

private func preparedSong() -> PreparedSong {
    var playback = fullSong().playback!
    playback.isPlaying = false
    return .init(playback: playback, lines: fullSong().lines, preparedAt: origin)
}

@Test func pausedBookmarkDoesNotAdvanceWhileWaitingForDeparture() throws {
    let prepared = preparedSong()
    let departed = origin.addingTimeInterval(6 * 3600)
    let resumed = try #require(prepared.resuming(at: departed, offset: 0))
    #expect(resumed.playback?.progress == 60)
    #expect(resumed.playback?.capturedAt == departed)
    #expect(resumed.playback?.isPlaying == true)
    #expect(resumed.isEstimated == true)
    #expect(resumed.canReuse(at: departed.addingTimeInterval(1)))
    #expect(!resumed.canReuse(at: departed.addingTimeInterval(16)))
    #expect(resumed.display(at: departed).current == "A")
    #expect(resumed.display(at: departed.addingTimeInterval(45)).current == "B")
    #expect(resumed.changeDates(after: departed).map { $0.timeIntervalSince(departed) } == [40, 140, 180])
}

@Test func oldFutureAndUnfinishedPreparationCannotStartOfflineClock() {
    let prepared = preparedSong()
    #expect(prepared.resuming(at: origin.addingTimeInterval(PreparedSong.maximumAge), offset: 0) == nil)
    #expect(prepared.resuming(at: origin.addingTimeInterval(-120), offset: 0) == nil)
    var missing = prepared
    missing.lines = []
    #expect(missing.resuming(at: origin, offset: 0) == nil)
    var playing = prepared
    playing.playback.isPlaying = true
    #expect(!playing.isComplete)
    var ended = prepared
    ended.playback.progress = ended.playback.duration
    #expect(!ended.isComplete)
}

@Test func preparationPersistsPausePositionAcrossProcessRestarts() throws {
    let old = preparedSong()
    let restored = try JSONDecoder().decode(PreparedSong.self, from: JSONEncoder().encode(old))
    #expect(restored == old)
    let resumed = try #require(restored.resuming(at: origin.addingTimeInterval(600), offset: 1.2))
    #expect(resumed.offset == 1.2)
    #expect(resumed.playback?.progress == old.playback.progress)
}

@Test func confirmedOnlineStateReplacesOfflineDepartureEstimate() throws {
    let departed = origin.addingTimeInterval(600)
    let estimated = try #require(preparedSong().resuming(at: departed, offset: 0))
    var confirmed = fullSong()
    confirmed.playback?.id = "different-song"
    confirmed.playback?.capturedAt = departed.addingTimeInterval(5)
    confirmed.playback?.progress = 5
    confirmed.updatedAt = departed.addingTimeInterval(5)
    #expect(confirmed.needsNewTimeline(comparedTo: estimated, at: confirmed.updatedAt))
    #expect(confirmed.isEstimated != true)
}
