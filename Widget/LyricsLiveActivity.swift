import ActivityKit
import SwiftUI
import WidgetKit

struct LyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            LiveLyricsView(state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color(red: 0.035, green: 0.08, blue: 0.065))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 5) {
                        Text(context.state.title).font(.caption2).foregroundStyle(.secondary)
                        Text(context.isStale ? "Lyrics sync paused" : context.state.current).font(.headline).lineLimit(2)
                        Text(context.state.next).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }.padding(.horizontal)
                }
            } compactLeading: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill").foregroundStyle(.green)
            } compactTrailing: {
                Text(context.isStale ? "Paused" : context.state.current).font(.caption2).lineLimit(1).frame(maxWidth: 90)
            } minimal: {
                Image(systemName: "music.note").foregroundStyle(.green)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

private struct LiveLyricsView: View {
    var state: LyricsActivityAttributes.ContentState
    var stale: Bool
    @Environment(\.activityFamily) private var family
    var body: some View {
        LyricsCard(title: state.title, current: stale ? "Lyrics sync paused" : state.current,
            next: stale ? "Start Lyrics Drive on your phone" : state.next,
            appearance: state.appearance ?? .standard, isEstimated: state.isEstimated == true)
            .padding(family == .small ? 10 : 16).foregroundStyle(.white)
    }
}
