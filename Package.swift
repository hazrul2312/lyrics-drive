// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LyricsDriveCore",
    products: [.library(name: "LyricsDriveCore", targets: ["LyricsDriveCore"])],
    targets: [
        .target(name: "LyricsDriveCore", path: "Shared", exclude: ["SharedStore.swift", "SpotifySession.swift", "LyricsService.swift", "LyricsActivityAttributes.swift", "LyricsCard.swift"], sources: ["LyricTimeline.swift", "LyricsCache.swift", "PreparedSong.swift", "SpotifyPlaybackResponse.swift", "LyricsArtistMatching.swift"]),
        .testTarget(name: "LyricsDriveCoreTests", dependencies: ["LyricsDriveCore"], path: "Tests")
    ]
)
