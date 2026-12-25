import AppIntents
import SwiftUI
import WidgetKit

struct LyricsEntry: TimelineEntry {
    var date: Date
    var snapshot: LyricsSnapshot
    var appearance: LyricsAppearance = SharedStore.appearance
}

struct LyricsProvider: TimelineProvider {
    func placeholder(in context: Context) -> LyricsEntry { .init(date: .now, snapshot: .empty) }
    func getSnapshot(in context: Context, completion: @escaping (LyricsEntry) -> Void) {
        completion(.init(date: .now, snapshot: SharedStore.snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LyricsEntry>) -> Void) {
        Task {
            let snapshot = await WidgetRefresh.run()
            let now = Date()
            let dates = [now] + snapshot.changeDates(after: now)
            let entries = dates.map { LyricsEntry(date: $0, snapshot: snapshot) }
            let end = dates.last ?? now
            // No per-second HTTP requests from the widget: lyric transitions are pre-scheduled.
            let refresh = snapshot.lines.isEmpty ? now.addingTimeInterval(30)
                : snapshot.playback?.isPlaying == true && end > now ? end.addingTimeInterval(1)
                : now.addingTimeInterval(snapshot.playback?.isPlaying == true ? 30 : 120)
            completion(Timeline(entries: entries, policy: .after(refresh)))
        }
    }
}

enum WidgetRefresh {
    static func run(force: Bool = false) async -> LyricsSnapshot {
        let requestedAt = Date()
        let old = SharedStore.snapshot
        // The app has fresher playback and is already polling. Avoid duplicate requests.
        if !force, old.canReuse(at: requestedAt) { return old }
        do {
            let playback = try await SpotifySession.shared.currentlyPlaying()
            var result = LyricsResult(lines: [], message: "Play a song in Spotify")
            if let playback {
                if old.playback?.id == playback.id, !old.lines.isEmpty {
                    result = .init(lines: old.lines, message: old.message)
                } else { result = try await LyricsService.shared.lyrics(for: playback) }
            }
            let fresh = LyricsSnapshot(playback: playback, lines: result.lines, message: result.message,
                offset: old.offset, updatedAt: Date())
            return try SharedStore.commit(fresh, requestedAt: requestedAt)
        } catch {
            // Cached timings can finish the current song; never pretend to know the next song.
            let latest = SharedStore.snapshot
            if latest.isLoading {
                return .init(playback: latest.playback, lines: [], message: "Lyrics unavailable, try again later or tap refresh",
                    offset: latest.offset, updatedAt: .distantPast)
            }
            return latest.offlineFallback() ?? latest
        }
    }
}

struct RefreshLyricsIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh lyrics"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        _ = await WidgetRefresh.run(force: true)
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.widgetKind)
        return .result()
    }
}

struct LyricsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedStore.widgetKind, provider: LyricsProvider()) { entry in
            LyricsWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color(red: 0.035, green: 0.08, blue: 0.065) }
        }
        .configurationDisplayName("Spotify synced lyrics")
        .description("Shows the current and next line on CarPlay. Start lyrics on your phone before you drive.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LyricsWidgetView: View {
    let entry: LyricsEntry
    var body: some View {
        let content = entry.snapshot.display(at: entry.date)
        Button(intent: RefreshLyricsIntent()) {
            LyricsCard(title: entry.snapshot.playback?.title ?? "Lyrics Drive", current: content.current,
                next: content.next, appearance: entry.appearance, isEstimated: entry.snapshot.isEstimated == true)
        }.buttonStyle(.plain).accessibilityHint("Tap to refresh Spotify lyrics")
    }
}
