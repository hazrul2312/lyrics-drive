import AppIntents

struct StartLyricsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Spotify lyrics"
    static let description = IntentDescription("Shows synced lyrics when CarPlay connects. Before first use, connect Spotify and turn on background sync in Lyrics Drive.")
    @MainActor
    func perform() async throws -> some IntentResult {
        guard SharedStore.load("spotify", as: SpotifyCredentials.self) != nil else {
            throw ServiceError.message("Open Lyrics Drive and connect Spotify first")
        }
        await LyricsEngine.shared.start(fromShortcut: true)
        return .result()
    }
}

struct StopLyricsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Spotify lyrics"
    static let description = IntentDescription("Stops lyrics and the background location session when CarPlay disconnects.")
    @MainActor
    func perform() async throws -> some IntentResult {
        await LyricsEngine.shared.stop(fromShortcut: true)
        return .result()
    }
}

struct LyricsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartLyricsIntent(), phrases: ["Start \(.applicationName)"], shortTitle: "Start lyrics", systemImageName: "quote.bubble")
        AppShortcut(intent: StopLyricsIntent(), phrases: ["Stop \(.applicationName)"], shortTitle: "Stop lyrics", systemImageName: "stop.circle")
        AppShortcut(intent: PrepareLyricsIntent(), phrases: ["Prepare \(.applicationName)"], shortTitle: "Prepare car lyrics", systemImageName: "car.side")
    }
}

struct PrepareLyricsIntent: AppIntent {
    static let title: LocalizedStringResource = "Prepare car lyrics"
    static let description = IntentDescription("Checks the song paused in Spotify and saves its full lyrics and position, without playing music or using location.")
    @MainActor func perform() async throws -> some IntentResult {
        guard await DeparturePreparation.shared.prepare(force: true) else {
            throw ServiceError.message(DeparturePreparation.shared.status)
        }
        DeparturePreparation.shared.schedule()
        return .result()
    }
}
