import ActivityKit
import Combine
import UIKit
import WidgetKit

@MainActor
final class LyricsEngine: ObservableObject {
    static let shared = LyricsEngine()
    @Published var snapshot = SharedStore.snapshot
    @Published var status = "Not started"
    @Published var isRunning = false
    @Published var timingOffset = UserDefaults.standard.double(forKey: "timingOffset")
    @Published var appearance = SharedStore.appearance
    private var appearanceUpdate: Task<Void, Never>?
    private var polling: Task<Void, Never>?
    private var ticking: Task<Void, Never>?
    private var activity: Activity<LyricsActivityAttributes>?
    private var lastState: LyricsActivityAttributes.ContentState?
    private var lastActivityUpdate = Date.distantPast
    private var generation = UUID()
    private var savedTimeline: LyricsSnapshot?
    private var failureCount = 0
    private var lastSuccessfulPoll = Date.distantPast
    private var wantsActivity = false

    func start(fromShortcut: Bool = false) async {
        guard SharedStore.load("spotify", as: SpotifyCredentials.self) != nil else {
            status = "Connect Spotify first"
            return
        }
        if fromShortcut, !isRunning,
            let prepared = DeparturePreparation.shared.takeForResume(at: Date(), offset: timingOffset) {
            snapshot = prepared
            status = "Offline · Estimated from paused position, waiting for Spotify"
            try? publishTimeline()
        }
        wantsActivity = true
        if activity == nil {
            activity = Activity<LyricsActivityAttributes>.activities.first
        }
        // A foreground app or LiveActivityIntent can create the activity here.
        if activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled {
            do {
                activity = try Activity.request(attributes: LyricsActivityAttributes(),
                    content: ActivityContent(state: makeState(), staleDate: Date().addingTimeInterval(30)), pushType: nil)
            } catch { status = "Live Activity did not start: \(error.localizedDescription); the widget still works" }
        }
        DriveSession.shared.start()
        guard !isRunning else { await refreshDisplay(); return }
        isRunning = true
        if let track = snapshot.playback, !snapshot.lines.isEmpty, snapshot.message == nil {
            try? SharedStore.rememberLyrics(snapshot.lines, for: track)
        }
        failureCount = 0
        let run = UUID()
        generation = run
        polling = Task {
            while !Task.isCancelled, self.generation == run {
                var delay: TimeInterval = 5
                do {
                    let playback = try await SpotifySession.shared.currentlyPlaying()
                    guard !Task.isCancelled, self.generation == run else { return }
                    DeparturePreparation.shared.observe(playback, lines: [])
                    var result = LyricsResult(lines: [], message: "Play a song in Spotify")
                    if let playback {
                        if self.snapshot.playback?.id == playback.id, !self.snapshot.lines.isEmpty {
                            result = .init(lines: self.snapshot.lines, message: self.snapshot.message)
                        } else {
                            // Clear the previous song immediately, even if the new lookup fails.
                            if self.snapshot.playback?.id != playback.id {
                                self.snapshot = .init(playback: playback, lines: [], message: "Finding synced lyrics…",
                                    offset: self.timingOffset, updatedAt: Date())
                                // Loading stays local; publish only the completed lookup.
                                await self.refreshDisplay()
                            }
                            do { result = try await LyricsService.shared.lyrics(for: playback) }
                            catch {
                                result = .init(lines: [], message: "Lyrics unavailable, retrying…")
                            }
                        }
                    }
                    guard !Task.isCancelled, self.generation == run else { return }
                    self.lastSuccessfulPoll = Date()
                    self.snapshot = .init(playback: playback, lines: result.lines, message: result.message,
                        offset: self.timingOffset, updatedAt: Date())
                    self.failureCount = 0
                    DeparturePreparation.shared.observe(playback, lines: result.lines)
                    self.status = playback == nil ? "Waiting for Spotify to play" : (result.message ?? "Syncing")
                    try self.publishTimeline()
                    await self.refreshDisplay()
                } catch {
                    guard !Task.isCancelled, self.generation == run else { return }
                    self.failureCount += 1
                    self.status = error.localizedDescription
                    if case ServiceError.rateLimited(let wait) = error { delay = wait }
                    else { delay = min(60, pow(2, Double(min(self.failureCount, 5))) + 3) }
                    if let offline = self.snapshot.offlineFallback() {
                        self.snapshot = offline
                        self.status = "Playback not confirmed · Using saved lyrics from the last position"
                        try? self.publishTimeline()
                        await self.refreshDisplay()
                    } else if Date().timeIntervalSince(self.lastSuccessfulPoll) > 30 {
                        self.snapshot = .init(playback: nil, lines: [], message: "Sync interrupted, check the connection on your phone", offset: self.timingOffset, updatedAt: Date())
                        try? self.publishTimeline()
                        await self.refreshDisplay()
                    }
                }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            }
        }
        ticking = Task {
            while !Task.isCancelled, self.generation == run {
                await self.refreshDisplay()
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
        }
    }

    func stop(fromShortcut: Bool = false) async {
        if fromShortcut, isRunning {
            DeparturePreparation.shared.rememberDriveEnd(snapshot, now: Date())
        }
        generation = UUID()
        wantsActivity = false
        isRunning = false
        polling?.cancel(); polling = nil
        ticking?.cancel(); ticking = nil
        DriveSession.shared.stop()
        for live in Activity<LyricsActivityAttributes>.activities {
            await live.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
        lastState = nil
        snapshot = .init(playback: nil, lines: [], message: "Lyrics stopped", offset: timingOffset, updatedAt: Date())
        try? SharedStore.save(snapshot, key: "snapshot")
        savedTimeline = nil
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.widgetKind)
        status = "Background sync stopped"
        DeparturePreparation.shared.schedule()
    }

    func updateOffset(_ value: Double) {
        timingOffset = value
        UserDefaults.standard.set(value, forKey: "timingOffset")
        snapshot.offset = value
        try? publishTimeline()
        Task { await refreshDisplay() }
    }

    private func publishTimeline() throws {
        guard !snapshot.isLoading else { return }
        // Save every successful poll so extensions can avoid duplicate cloud queries.
        try SharedStore.save(snapshot, key: "snapshot")
        guard snapshot.needsNewTimeline(comparedTo: savedTimeline, at: Date()) else { return }
        savedTimeline = snapshot
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.widgetKind)
    }

    private func makeState() -> LyricsActivityAttributes.ContentState {
        let display = snapshot.display(at: Date())
        return .init(title: String((snapshot.playback?.title ?? "Lyrics Drive").prefix(120)),
            artist: String((snapshot.playback?.artist ?? "Spotify synced lyrics").prefix(100)),
            current: String(display.current.prefix(350)), next: String(display.next.prefix(350)),
            isPlaying: snapshot.playback?.isPlaying ?? false, appearance: appearance,
            isEstimated: snapshot.isEstimated)
    }

    func updateAppearance(_ value: LyricsAppearance) {
        appearance = value
        appearanceUpdate?.cancel()
        appearanceUpdate = Task {
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            do {
                try SharedStore.save(value, key: "appearance")
                WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.widgetKind)
                await refreshDisplay()
            } catch { status = error.localizedDescription }
        }
    }

    private func refreshDisplay() async {
        guard wantsActivity, let activity else { return }
        if activity.activityState == .dismissed || activity.activityState == .ended {
            self.activity = nil
            lastState = nil
            return // Respect dismissal; don't resurrect an activity in the background.
        }
        let state = makeState()
        // Keep a long verse, instrumental gap or paused track from becoming stale
        // merely because its words have not changed for 45 seconds.
        guard state != lastState || Date().timeIntervalSince(lastActivityUpdate) >= 20 else { return }
        lastState = state
        lastActivityUpdate = Date()
        let nextChange = snapshot.changeDates(after: Date()).first ?? Date().addingTimeInterval(45)
        await activity.update(ActivityContent(state: state, staleDate: min(nextChange.addingTimeInterval(10), Date().addingTimeInterval(45))))
    }
}
