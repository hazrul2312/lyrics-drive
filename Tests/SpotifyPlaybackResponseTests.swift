import Foundation
import Testing
@testable import LyricsDriveCore

private let replyTime = Date(timeIntervalSince1970: 1000)
private func decodeReply(_ json: String, status: Int = 200) throws -> SpotifyPlaybackResult {
    try .decode(Data(json.utf8), status: status, receivedAt: replyTime)
}
private func trackReply(progress: String = "60000", playing: Bool = false, local: Bool = false) -> String {
    """
    {"is_playing":\(playing),"progress_ms":\(progress),"currently_playing_type":"track",
     "item":{"id":"song","name":"Fixture","duration_ms":180000,"is_local":\(local),
     "artists":[{"name":"Artist"},{"name":"Guest"}],"album":{"name":"Album","images":[]}}}
    """
}

@Test func pausedStateKeepsExactBookmark() throws {
    let reply = try decodeReply(trackReply())
    let playback = try #require(reply.playback)
    #expect(!playback.isPlaying)
    #expect(playback.artist == "Artist")
    #expect(playback.creditedArtists == ["Artist", "Guest"])
    #expect(playback.progress == 60)
    #expect(playback.position(at: replyTime.addingTimeInterval(3600), offset: 0) == 60)
}

@Test func playingStateUsesResponseAnchor() throws {
    let playback = try #require(try decodeReply(trackReply(playing: true)).playback)
    #expect(playback.position(at: replyTime.addingTimeInterval(5), offset: 0) == 65)
}

@Test func noSessionAndNullTrackHaveDifferentDiagnostics() throws {
    let empty = try decodeReply("", status: 204)
    let null = try decodeReply(#"{"item":null,"is_playing":false,"progress_ms":null}"#)
    #expect(empty.playback == nil)
    #expect(null.playback == nil)
    #expect(empty.summary != null.summary)
}

@Test func missingOrInvalidPositionCannotInventOfflineBookmark() throws {
    for position in ["null", "-1", "180001"] {
        #expect(try decodeReply(trackReply(progress: position)).playback == nil)
    }
    #expect(try decodeReply(trackReply(progress: "0")).playback?.progress == 0)
}

@Test func nonMusicDoesNotRequireTrackFields() throws {
    for kind in ["episode", "ad", "unknown"] {
        let json = "{\"currently_playing_type\":\"\(kind)\",\"item\":{\"type\":\"\(kind)\"}}"
        #expect(try decodeReply(json).playback == nil)
    }
}

@Test func localTrackIsNotCachedAsSpotifyTrack() throws {
    #expect(try decodeReply(trackReply(local: true)).playback == nil)
}

@Test func invalidResponseIsAnErrorRatherThanNoSong() {
    #expect(throws: (any Error).self) { try decodeReply("not JSON") }
}
