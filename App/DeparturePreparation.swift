import BackgroundTasks
import Combine
import UIKit

@MainActor
final class DeparturePreparation: ObservableObject {
    static let shared = DeparturePreparation()
    static let taskID = "io.github.lyricsdrive.prepare"
    @Published private(set) var enabled = UserDefaults.standard.object(forKey: "prepare.enabled") as? Bool ?? true
    @Published private(set) var song = SharedStore.load("prepared-song-v1", as: PreparedSong.self)
    @Published private(set) var isPreparing = false
    @Published private(set) var status = "Waiting to check for a paused Spotify song"
    private var registered = false
    private var lastAttempt = Date.distantPast
    private var generation = UUID()
    private var latestObservation = Date.distantPast

    var backgroundAccessDescription: String {
        UIApplication.shared.backgroundRefreshStatus == .available ? "Background refresh is allowed" : "Background refresh is not allowed"
    }

    #if targetEnvironment(simulator)
    func installPreview(_ preview: PreparedSong) {
        song = preview
        status = "Paused song is ready"
    }
    #endif

    func register() {
        guard !registered else { return }
        registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskID, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            Task { @MainActor in self.handle(task) }
        }
        schedule()
    }

    func schedule() {
        guard enabled, SharedStore.load("spotify", as: SpotifyCredentials.self) != nil else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
        // Earliest eligible time, not a promise that iOS will launch at this time.
        request.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        do {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskID)
            try BGTaskScheduler.shared.submit(request)
        } catch { status = "Background preparation not scheduled: \(error.localizedDescription)" }
    }

    private func handle(_ task: BGAppRefreshTask) {
        schedule()
        let work = Task { @MainActor in
            let success = await self.prepare()
            task.setTaskCompleted(success: success && !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: "prepare.enabled")
        if value { schedule(); Task { await prepare(force: true) } }
        else { disconnect(); status = "Automatic standby is off" }
    }

    /// Called while normal lyric sync is already obtaining a confirmed state.
    func observe(_ playback: Playback?, lines: [LyricLine]) {
        guard enabled else { return }
        guard let playback else { return } // No cloud state does not identify a different song.
        guard playback.capturedAt >= latestObservation else { return }
        if let old = song, old.playback.capturedAt > playback.capturedAt { return }
        latestObservation = playback.capturedAt
        if let old = song, old.playback.id != playback.id {
            SharedStore.remove("prepared-song-v1"); song = nil
        }
        if playback.isPlaying {
            if song != nil { SharedStore.remove("prepared-song-v1"); song = nil }
            status = "Now playing; will prepare after you pause"
            return
        }
        let candidate = PreparedSong(playback: playback, lines: lines, preparedAt: Date())
        guard candidate.isComplete else { return }
        save(candidate)
    }

    func rememberDriveEnd(_ snapshot: LyricsSnapshot, now: Date) {
        guard enabled, let candidate = PreparedSong.atDriveEnd(snapshot, now: now),
              candidate.playback.capturedAt >= latestObservation else { return }
        latestObservation = now
        if let old = song, old.isUsable(at: now), old.playback.id == candidate.playback.id,
           old.positionEstimated != true, candidate.positionEstimated == true { return }
        save(candidate)
    }

    private func save(_ candidate: PreparedSong) {
        do {
            try SharedStore.save(candidate, key: "prepared-song-v1")
            song = candidate
            status = candidate.positionEstimated == true ? "Estimated last position saved" : "Paused song is ready"
        } catch { status = error.localizedDescription }
    }

    @discardableResult
    func prepare(force: Bool = false) async -> Bool {
        guard enabled, !isPreparing, SharedStore.load("spotify", as: SpotifyCredentials.self) != nil else { return false }
        if !force, Date().timeIntervalSince(lastAttempt) < 60 { return song?.isUsable(at: Date()) == true }
        lastAttempt = Date()
        let session = generation
        isPreparing = true
        status = "Checking for a paused song…"
        defer { isPreparing = false }
        do {
            let lookup = try await SpotifySession.shared.departurePlayback()
            try Task.checkCancellation()
            guard enabled, generation == session,
                  SharedStore.load("spotify", as: SpotifyCredentials.self) != nil else { return false }
            guard let playback = lookup.playback else {
                let usable = song?.isUsable(at: Date()) == true
                status = lookup.detail + (usable ? ". The last saved position can be used." : ". No saved record is available yet.")
                return usable
            }
            observe(playback, lines: [])
            if playback.isPlaying { return true }
            let lyrics = try await LyricsService.shared.lyrics(for: playback)
            try Task.checkCancellation()
            guard enabled, generation == session,
                playback.capturedAt >= latestObservation,
                SharedStore.load("spotify", as: SpotifyCredentials.self) != nil else { return false }
            guard !lyrics.lines.isEmpty else {
                // A confirmed different paused song must not leave an old bookmark armed.
                SharedStore.remove("prepared-song-v1"); song = nil
                status = lyrics.message ?? "No synced lyrics for this song"
                return false
            }
            observe(playback, lines: lyrics.lines)
            return song?.playback.id == playback.id
        } catch is CancellationError { status = "Check ended, waiting for the next background chance"; return false }
        catch {
            guard enabled, generation == session else { return false }
            status = "Preparation not finished: \(error.localizedDescription)"
            return false
        }
    }

    func takeForResume(at now: Date, offset: TimeInterval) -> LyricsSnapshot? {
        guard enabled, let prepared = song, let snapshot = prepared.resuming(at: now, offset: offset) else { return nil }
        // Consume once: another offline trip must not restart an old pause bookmark.
        SharedStore.remove("prepared-song-v1"); song = nil
        latestObservation = max(latestObservation, now)
        status = "Used for this drive, waiting for internet"
        return snapshot
    }

    func disconnect() {
        generation = UUID()
        latestObservation = .distantPast
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskID)
        SharedStore.remove("prepared-song-v1")
        song = nil
    }
}
