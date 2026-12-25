import Foundation
import Testing
@testable import LyricsDriveCore

@Test func spotifyArtistNameFindsChineseCatalogName() {
    #expect(LyricsArtistMatching.searchNames("Yitai Wang") == ["王以太", "yitai wang"])
    #expect(LyricsArtistMatching.sameArtist("Yitai Wang", "王以太"))
    #expect(LyricsArtistMatching.sameArtist("Boss Shady", "謝帝"))
    #expect(LyricsArtistMatching.sameArtist("Deng Dianguo", "邓典果DDG"))
}

@Test func pinyinMatchesAcrossScriptsWithoutMergingChineseHomophones() {
    #expect(LyricsArtistMatching.sameArtist("Jay", "周杰伦") == false)
    #expect(LyricsArtistMatching.sameArtist("Jielun Zhou", "周杰倫"))
    #expect(LyricsArtistMatching.sameArtist("Zhou Jielun", "周杰伦"))
    #expect(LyricsArtistMatching.sameArtist("王一泰", "王以太") == false)
    #expect(LyricsArtistMatching.sameArtist("   ", "") == false)
}

@Test func chineseStageNameUsesCatalogSearchAlias() {
    #expect(LyricsArtistMatching.searchNames("华云龙KLE") == ["华云龙", "华云龙kle"])
    #expect(LyricsArtistMatching.searchNames("華雲龍 KLE").first == "华云龙")
    #expect(LyricsArtistMatching.sameArtist("华云龙KLE", "华云龙"))
    #expect(!LyricsArtistMatching.sameArtist("华云龙KLE", "华云隆"))
}

@Test func fuzzyArtistSearchWorksWithoutAnAliasEntry() {
    #expect(LyricsArtistMatching.searchNames("DJ 林海") == ["dj 林海", "林海"])
    #expect(LyricsArtistMatching.sameArtist("林海 DJ", "林海"))
    #expect(LyricsArtistMatching.sameArtist("林海 DJ", "Hai Lin"))
    #expect(!LyricsArtistMatching.sameArtist("林海 DJ", "林海 MC"))
    #expect(!LyricsArtistMatching.sameArtist("林海 / DJ", "林海"))
    #expect(LyricsArtistMatching.sameArtist("A.B. Music", "A B Music"))
}

@Test func fuzzyTitlesKeepRecordingQualifiers() {
    #expect(LyricsArtistMatching.sameTitle("重慶到成都", "重庆到成都"))
    #expect(LyricsArtistMatching.sameTitle("重慶到成都 (feat. Rich4ever & NOTTIBO1)", "重庆到成都"))
    #expect(LyricsArtistMatching.sameTitle("Track — Live", "Track (Live)"))
    #expect(!LyricsArtistMatching.sameTitle("Track", "Track (Live)"))
}

@Test func xieDiCollaborationMatchesOnlyTheCorrectRecording() {
    let song = Playback(id: "test", title: "重慶到成都", artist: "謝帝", album: "",
        duration: 228, progress: 0, isPlaying: false, capturedAt: .distantPast,
        creditedArtists: ["謝帝", "Rich4ever", "NOTTIBO1"])
    #expect(LyricsArtistMatching.matchesRecording(title: "重庆到成都", artist: "谢帝, Rich4ever, NOTTIBO1",
        duration: 228, track: song))
    #expect(LyricsArtistMatching.matchesRecording(title: "重庆到成都", artist: "NOTTIBO1",
        duration: 228, track: song))
    #expect(!LyricsArtistMatching.matchesRecording(title: "重庆到成都", artist: "谢帝",
        duration: 0, track: song))
    #expect(!LyricsArtistMatching.matchesRecording(title: "重庆到成都 (Live)", artist: "谢帝",
        duration: 228, track: song))
}
